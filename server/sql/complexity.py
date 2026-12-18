import logging
from dav_tools import database
from sqlscope import Dialect, Query
from sqlscope.query.query_complexity import QueryComplexity


logger = logging.getLogger(__name__)

METRICS = (
    'ctes',
    'set_operations',
    'subqueries',
    'max_subquery_depth',
    'functions',
    'aggregation_functions',
    'window_functions',
    'distinct_column_references',
    'projections',
    'projection_stars',
    'projections_operations',
    'table_references',
    'distinct_table_references',
    'join_and_or',
    'joins_arithmetic_operations',
    'joins_equalities',
    'joins_inequalities',
    'joins_natural',
    'joins_inner',
    'joins_outer',
    'joins_self',
    'joins_cross',
    'from_subqueries',
    'where_and_or',
    'where_arithmetic_operations',
    'where_equalities',
    'where_inequalities',
    'group_by_columns',
    'having_and_or',
    'having_equalities',
    'having_inequalities',
    'order_by_columns',
    'has_distinct',
    'has_limit',
    'has_offset',
)
COLUMNS = tuple(f'complexity_{metric}' for metric in METRICS)
COLUMN_SQL = database.sql.SQL(', ').join(map(database.sql.Identifier, COLUMNS))
VALUE_SQL = database.sql.SQL(', ').join(map(database.sql.Placeholder, COLUMNS))


def complexity_values(complexity: QueryComplexity | None) -> dict[str, int | bool | None]:
    return {
        column: getattr(complexity, metric) if complexity is not None else None
        for column, metric in zip(COLUMNS, METRICS)
    }


def select_complexity(sql: str, dialect: Dialect) -> QueryComplexity | None:
    """Return the SQLScope metrics for the first statement if it is a SELECT."""
    try:
        query = Query(sql, dialect=dialect)
        if query.parsed.get_type() == 'SELECT':
            return query.complexity()
    except Exception as error:
        # Analysis is best effort so unsupported SQL can still be saved.
        logger.debug('SQL complexity analysis failed (%s)', type(error).__name__)

    return None


def solution_complexity(solutions: list[str], dialect: Dialect) -> QueryComplexity | None:
    """Measure the first exercise solution when one is available."""
    return select_complexity(solutions[0], dialect) if solutions else None
