import argparse
import json
import multiprocessing
import os
from concurrent.futures import ProcessPoolExecutor
from functools import partial

from dav_tools import database, messages
from sqlscope import Dialect
from sqlscope.query.query_complexity import QueryComplexity
from tqdm import tqdm

from server.db.admin.connection import SCHEMA, db
from server.sql.complexity import (
    COLUMN_SQL,
    VALUE_SQL,
    complexity_values,
    select_complexity,
    solution_complexity,
)


def calculate_complexity(
    table: str, row: tuple[int, str, str | None, bool]
) -> tuple[int, str, QueryComplexity | None, str | None]:
    row_id, source, dbms, eligible = row
    try:
        dialect = Dialect(dbms) if dbms else Dialect.POSTGRES
        if table == 'exercises':
            complexity = solution_complexity(json.loads(source), dialect)
        else:
            complexity = select_complexity(source, dialect) if eligible else None
    except (ValueError, TypeError) as error:
        return row_id, source, None, str(error)

    return row_id, source, complexity, None


def recategorize(
    table: str, start: int, end: int | None, executor: ProcessPoolExecutor | None = None
) -> int:
    schema = database.sql.Identifier(SCHEMA)
    if table == 'queries':
        source_column = 'query'
        rows_sql = database.sql.SQL('''
            SELECT q.id, q.query, a.dbms, q.query_type = 'SELECT'
            FROM {schema}.queries q
            JOIN {schema}.query_batches b ON b.id = q.batch_id
            JOIN {schema}.exercises e ON e.id = b.exercise_id
            JOIN {schema}.activities a ON a.id = e.activity_id
            WHERE q.id > %(after)s AND q.id <= COALESCE(%(end)s, q.id)
              AND (q.query_type = 'SELECT' OR q.complexity_projections IS NOT NULL)
        ''')
    else:
        source_column = 'solutions'
        rows_sql = database.sql.SQL('''
            SELECT e.id, e.solutions, a.dbms, TRUE
            FROM {schema}.exercises e
            JOIN {schema}.activities a ON a.id = e.activity_id
            WHERE e.id > %(after)s AND e.id <= COALESCE(%(end)s, e.id)
        ''')

    rows_sql = rows_sql.format(schema=schema)
    count_sql = database.sql.SQL('SELECT COUNT(*) FROM ({rows}) AS eligible_rows').format(rows=rows_sql)
    batch_sql = rows_sql + database.sql.SQL(' ORDER BY id LIMIT 1000')
    # Keep a concurrent exercise edit from being overwritten by an older calculation.
    update_sql = database.sql.SQL('''
        UPDATE {schema}.{table}
        SET ({complexity_columns}) = ROW({complexity_values})
        WHERE id = %(id)s AND {source} = %(source)s
          AND ROW({complexity_columns}) IS DISTINCT FROM ROW({complexity_values})
        RETURNING id
    ''').format(
        schema=schema,
        table=database.sql.Identifier(table),
        source=database.sql.Identifier(source_column),
        complexity_columns=COLUMN_SQL,
        complexity_values=VALUE_SQL,
    )

    after = start - 1
    changed = 0
    calculate = partial(calculate_complexity, table)
    with db.connect() as connection, tqdm(desc=table, unit='row', dynamic_ncols=True) as progress:
        connection.execute(count_sql, {'after': after, 'end': end})
        total = connection.fetch_all()[0][0]
        progress.total = total
        progress.set_postfix(remaining=total)
        while True:
            connection.execute(batch_sql, {'after': after, 'end': end})
            rows = connection.fetch_all()
            if not rows:
                break

            results = executor.map(calculate, rows, chunksize=8) if executor else map(calculate, rows)
            for row_id, source, complexity, error in results:
                if error is not None:
                    messages.error(f'Error processing {table} ID {row_id}: {error}')
                else:
                    connection.execute(update_sql, {
                        'id': row_id,
                        'source': source,
                        **complexity_values(complexity),
                    })
                    changed += len(connection.fetch_all())
                progress.set_postfix(remaining=max(total - progress.n - 1, 0), refresh=False)
                progress.update(1)
            after = rows[-1][0]

    return changed


def main() -> None:
    parser = argparse.ArgumentParser(description='Recalculate stored SQL complexity.')
    parser.add_argument('--table', choices=('queries', 'exercises', 'both'), default='both')
    parser.add_argument('-s', '--start', type=int, default=1, help='first ID (inclusive)')
    parser.add_argument('-e', '--end', type=int, help='last ID (inclusive)')
    cpu_count = getattr(os, 'process_cpu_count', os.cpu_count)()
    parser.add_argument(
        '--workers', type=int, default=cpu_count or 1,
        help='number of calculation processes (default: all available CPUs)',
    )
    args = parser.parse_args()
    if args.end is not None and args.end < args.start:
        parser.error('--end must be greater than or equal to --start')
    if args.workers < 1:
        parser.error('--workers must be at least 1')

    tables = ('queries', 'exercises') if args.table == 'both' else (args.table,)
    with ProcessPoolExecutor(args.workers, mp_context=multiprocessing.get_context('spawn')) as executor:
        for table in tables:
            changed = recategorize(table, args.start, args.end, executor if args.workers > 1 else None)
            messages.info(f'Updated complexity for {changed} rows in {table}.')


if __name__ == '__main__':
    main()
