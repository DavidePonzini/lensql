import argparse
from concurrent.futures import ProcessPoolExecutor
from contextlib import nullcontext
import multiprocessing
import os

from dav_tools import database


def parse_args(description: str, *worker_flags: str) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=description)
    cpu_count = getattr(os, 'process_cpu_count', os.cpu_count)()
    parser.add_argument(
        '--workers', *worker_flags, type=int, default=cpu_count or 1,
        help='number of calculation processes (default: all available CPUs)',
    )
    parser.add_argument('-s', '--start', type=int, default=1, help='first query ID (inclusive)')
    parser.add_argument('-e', '--end', type=int, help='last query ID (inclusive)')
    args = parser.parse_args()
    if args.end is not None and args.end < args.start:
        parser.error('--end must be greater than or equal to --start')
    if args.workers < 1:
        parser.error('--workers must be at least 1')
    return args


def worker_pool(workers: int):
    if workers == 1:
        return nullcontext()
    return ProcessPoolExecutor(workers, mp_context=multiprocessing.get_context('spawn'))


def count_queries(connection, selection, start: int, end: int | None) -> int:
    statement = database.sql.SQL('SELECT COUNT(*) FROM ({selection}) AS eligible').format(
        selection=selection,
    )
    connection.execute(statement, {'after': start - 1, 'end': end})
    return connection.fetch_one()[0]


def query_batches(connection, selection, start: int, end: int | None):
    statement = selection + database.sql.SQL(' ORDER BY id LIMIT 1000')
    after = start - 1
    while True:
        connection.execute(statement, {'after': after, 'end': end})
        rows = connection.fetch_all()
        if not rows:
            return
        yield rows
        after = rows[-1][0]
