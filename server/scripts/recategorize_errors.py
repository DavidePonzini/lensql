from concurrent.futures import as_completed
from dataclasses import dataclass

from dav_tools import database, messages
from sqlchecker import build_catalog, get_errors, detectors, DetectedError
from sqlscope import Catalog, Dialect
from tqdm import tqdm

from server.db.admin import Query, Activity
from server.db.admin.connection import db, SCHEMA
from server.db.users import get_database
from server.scripts.recategorization import count_queries, parse_args, query_batches, worker_pool


SerializedError = tuple[int, list[str], str]

@dataclass
class DBInfo:
    catalog: Catalog
    search_path: str

DB_INFO_CACHE: dict[Dialect, DBInfo] = {}

DETECTORS: list[type[detectors.BaseDetector]] = [
    detectors.SyntaxErrorDetector,
    detectors.SemanticErrorDetector,
    detectors.LogicalErrorDetector,
    detectors.ComplicationDetector,
]

def detect_errors(query: Query) -> list[DetectedError]:
    context_columns, context_unique_constraints, context_functions = query.get_context()

    activity = Activity(query.query_batch.exercise.activity_id)

    user_catalog = build_catalog(
        columns_info=context_columns,
        unique_constraints_info=context_unique_constraints,
        functions_info=context_functions,
    )
    # use SYSTEM_CATALOGS to cache system catalogs for each dbms type
    if activity.dbms not in DB_INFO_CACHE:
        DB_INFO_CACHE[activity.dbms] = DBInfo(
            catalog=get_database('lens', activity.dbms).get_system_catalog(),
            search_path=get_database('lens', activity.dbms).get_system_search_path(),
        )
    system_catalog = DB_INFO_CACHE[activity.dbms].catalog
    system_search_path = DB_INFO_CACHE[activity.dbms].search_path
    catalog = user_catalog.merge(system_catalog)

    return get_errors(
                    query_str=query.sql_string,
                    solutions=query.query_batch.exercise.solutions,
                    catalog=catalog,
                    search_path=f'{system_search_path}{query.search_path}',
                    solution_search_path=activity.search_path,
                    detectors=DETECTORS,
                    dialect=activity.dbms
                )

def process_query(query_id: int) -> tuple[int, int, list[SerializedError], str | None]:
    query = Query(query_id)

    try:
        old_count = len(query.errors)
        errors = detect_errors(query)
    except Exception as e:
        return query_id, 0, [], str(e)

    return query_id, old_count, [
        (error.error.value, [str(v) for v in error.data], error.message)
        for error in errors
    ], None

def recategorize_errors(workers: int, start: int, end: int | None) -> tuple[int, int]:
    schema = database.sql.Identifier(SCHEMA)
    selection = database.sql.SQL("""
        SELECT id
        FROM {schema}.queries
        WHERE query_type = 'SELECT' AND id > %(after)s AND id <= COALESCE(%(end)s, id)
    """).format(schema=schema)
    lock = database.sql.SQL("""
        SELECT id FROM {schema}.queries WHERE id = %(query_id)s FOR UPDATE
    """).format(schema=schema)
    delete = database.sql.SQL("""
        DELETE FROM {schema}.has_error WHERE query_id = %(query_id)s
    """).format(schema=schema)
    insert = database.sql.SQL("""
        INSERT INTO {schema}.has_error (query_id, error_id, details, message)
        VALUES (%(query_id)s, %(error_id)s, %(details)s, %(message)s)
    """).format(schema=schema)

    old_count = 0
    new_count = 0
    with db.connect() as connection, worker_pool(workers) as executor:
        total = count_queries(connection, selection, start, end)
        with tqdm(total=total, desc='queries', unit='row', dynamic_ncols=True) as progress:
            progress.set_postfix(remaining=total, errors='+0')
            for batch in query_batches(connection, selection, start, end):
                query_ids = [row[0] for row in batch]
                if executor:
                    futures = [executor.submit(process_query, query_id) for query_id in query_ids]
                    results = (future.result() for future in as_completed(futures))
                else:
                    results = map(process_query, query_ids)

                for query_id, query_old_count, errors, error in results:
                    if error is not None:
                        messages.error(f'Error processing query {query_id}: {error}')
                    else:
                        params = {'query_id': query_id}
                        connection.execute(lock, params, commit=False)
                        if connection.fetch_one() is not None:
                            connection.execute(delete, params, commit=False)
                            for error_id, details, message in errors:
                                connection.execute(insert, {
                                    **params,
                                    'error_id': error_id,
                                    'details': details,
                                    'message': message,
                                }, commit=False)
                            old_count += query_old_count
                            new_count += len(errors)
                        connection.commit()

                    progress.set_postfix(
                        remaining=max(total - progress.n - 1, 0),
                        errors=f'{new_count - old_count:+d}',
                        refresh=False,
                    )
                    progress.update(1)
    return old_count, new_count


if __name__ == '__main__':
    args = parse_args('Recalculate stored query errors.', '-j', '--jobs')
    old_count, new_count = recategorize_errors(args.workers, args.start, args.end)
    messages.info(f'Detected {old_count} -> {new_count} errors total.')
