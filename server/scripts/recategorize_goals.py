from dav_tools import database, messages
from tqdm import tqdm

from server.db.admin.connection import SCHEMA, db
from server.scripts.recategorization import count_queries, parse_args, query_batches, worker_pool
from server.sql.code import SQLCode


PRESERVED_GOALS = {'BUILTIN', 'CHECK_SOLUTION'}


def process_query(row: tuple[int, str, str, str | None]):
    query_id, sql, query_type, current_goal = row
    if current_goal in PRESERVED_GOALS:
        return query_id, current_goal, current_goal, None

    try:
        query_goal = SQLCode(sql, builtin=query_type == 'BUILTIN').query_goal
    except Exception as error:
        return query_id, current_goal, None, str(error)

    return query_id, current_goal, query_goal, None


def recategorize_goals(workers: int, start: int, end: int | None) -> int:
    schema = database.sql.Identifier(SCHEMA)
    selection = database.sql.SQL('''
        SELECT id, query, query_type, query_goal
        FROM {schema}.queries
        WHERE id > %(after)s AND id <= COALESCE(%(end)s, id)
    ''').format(schema=schema)

    update = database.sql.SQL('''
        UPDATE {schema}.queries
        SET query_goal = %(query_goal)s
        WHERE id = %(query_id)s AND query_goal IS NOT DISTINCT FROM %(current_goal)s
        RETURNING id
    ''').format(schema=schema)

    changed_count = 0
    with db.connect() as connection, worker_pool(workers) as executor:
        total = count_queries(connection, selection, start, end)
        with tqdm(total=total, desc='queries', unit='row', dynamic_ncols=True) as progress:
            progress.set_postfix(remaining=total, changed=changed_count)
            for batch in query_batches(connection, selection, start, end):
                results = executor.map(process_query, batch, chunksize=8) if executor else map(process_query, batch)
                for query_id, current_goal, query_goal, error in results:
                    if error is not None:
                        messages.error(f'Error processing query {query_id}: {error}')
                    elif query_goal != current_goal:
                        connection.execute(update, {
                            'query_id': query_id,
                            'query_goal': query_goal,
                            'current_goal': current_goal,
                        })
                        changed_count += len(connection.fetch_all())

                    progress.set_postfix(
                        remaining=max(total - progress.n - 1, 0), changed=changed_count, refresh=False,
                    )
                    progress.update(1)
    return changed_count


if __name__ == '__main__':
    args = parse_args('Recalculate stored query goals.')
    changed_count = recategorize_goals(args.workers, args.start, args.end)
    messages.info(f'Recategorized query_goal for {changed_count} queries.')
