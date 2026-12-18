BEGIN;
SET SEARCH_PATH TO mart_core;

DROP SCHEMA IF EXISTS mart_core CASCADE;
CREATE SCHEMA IF NOT EXISTS mart_core;


CREATE MATERIALIZED VIEW dim_user AS
SELECT
    username AS user_id,
    school,
    is_teacher,
    is_admin,
    registration_ts
FROM lensql.users
WITH NO DATA;
CREATE UNIQUE INDEX ON dim_user (user_id);

CREATE MATERIALIZED VIEW dim_activity AS
SELECT
    id AS activity_id,
    name,
    description,
    dbms,
    activity_start_ts,
    activity_end_ts,
    domain IS NOT NULL AS is_generated,
    domain AS generation_domain
FROM lensql.activities
WITH NO DATA;
CREATE UNIQUE INDEX ON dim_activity (activity_id);

CREATE MATERIALIZED VIEW dim_exercise AS
SELECT
    id AS exercise_id,
    activity_id,
    title,
    request,
    JSONB_ARRAY_LENGTH(solutions::JSONB) AS num_solutions,
    JSONB_ARRAY_LENGTH(solutions::JSONB) > 0 AS has_solutions,
    is_hidden,
    created_by,
    created_ts,
    generation_difficulty IS NOT NULL AS is_generated,
    generation_difficulty,
    generation_error
FROM lensql.exercises
WITH NO DATA;
CREATE UNIQUE INDEX ON dim_exercise (exercise_id);

CREATE MATERIALIZED VIEW dim_error AS
SELECT
    id AS error_id,
    category,
    subcategory,
    name
FROM lensql.errors
WITH NO DATA;
CREATE UNIQUE INDEX ON dim_error (error_id);

CREATE MATERIALIZED VIEW dim_query AS
SELECT
    id AS query_id,
    batch_id,
    ts AS query_ts,
    query_type,
    query_goal,
    success
FROM lensql.queries
WITH NO DATA;
CREATE UNIQUE INDEX ON dim_query (query_id);

CREATE MATERIALIZED VIEW dim_query_batch AS
SELECT
    id AS batch_id,
    username AS user_id,
    exercise_id
FROM lensql.query_batches
WITH NO DATA;
CREATE UNIQUE INDEX ON dim_query_batch (batch_id);

CREATE MATERIALIZED VIEW dim_activity_membership AS
SELECT
    username AS user_id,
    activity_id,
    is_active,
    is_owner,
    joined_ts
FROM lensql.activity_members
WITH NO DATA;
CREATE UNIQUE INDEX ON dim_activity_membership (user_id, activity_id);

CREATE MATERIALIZED VIEW fact_query_intermediate AS
SELECT
    q.id AS query_id,
    q.batch_id,
    b.username AS user_id,
    b.exercise_id,
    e.activity_id,
    q.ts AS query_ts,
    q.success
FROM lensql.queries q
JOIN lensql.query_batches b ON b.id = q.batch_id
JOIN lensql.exercises e ON e.id = b.exercise_id
WHERE q.query_goal = 'FOCUSED'
WITH NO DATA;
CREATE UNIQUE INDEX ON fact_query_intermediate (query_id);

CREATE MATERIALIZED VIEW fact_query_submission AS
SELECT
    q.id AS query_id,
    q.batch_id,
    b.username AS user_id,
    b.exercise_id,
    e.activity_id,
    q.ts AS query_ts,
    q.success,
    s.is_correct,
    s.solution_ts
FROM lensql.queries q
JOIN lensql.query_batches b ON b.id = q.batch_id
JOIN lensql.exercises e ON e.id = b.exercise_id
LEFT JOIN lensql.exercise_solutions s ON s.id = q.id
WHERE q.query_goal = 'CHECK_SOLUTION'
WITH NO DATA;
CREATE UNIQUE INDEX ON fact_query_submission (query_id);

CREATE MATERIALIZED VIEW fact_query_structure AS
SELECT
    id AS exercise_id,
    NULL::integer AS query_id,
    complexity_ctes AS ctes,
    complexity_set_operations AS set_operations,
    complexity_subqueries AS subqueries,
    complexity_max_subquery_depth AS max_subquery_depth,
    complexity_functions AS functions,
    complexity_aggregation_functions AS aggregation_functions,
    complexity_window_functions AS window_functions,
    complexity_distinct_column_references AS distinct_column_references,
    complexity_projections AS projections,
    complexity_projection_stars AS projection_stars,
    complexity_projections_operations AS projections_operations,
    complexity_table_references AS table_references,
    complexity_distinct_table_references AS distinct_table_references,
    complexity_join_and_or AS join_and_or,
    complexity_joins_arithmetic_operations AS joins_arithmetic_operations,
    complexity_joins_equalities AS joins_equalities,
    complexity_joins_inequalities AS joins_inequalities,
    complexity_joins_natural AS joins_natural,
    complexity_joins_inner AS joins_inner,
    complexity_joins_outer AS joins_outer,
    complexity_joins_self AS joins_self,
    complexity_joins_cross AS joins_cross,
    complexity_from_subqueries AS from_subqueries,
    complexity_where_and_or AS where_and_or,
    complexity_where_arithmetic_operations AS where_arithmetic_operations,
    complexity_where_equalities AS where_equalities,
    complexity_where_inequalities AS where_inequalities,
    complexity_group_by_columns AS group_by_columns,
    complexity_having_and_or AS having_and_or,
    complexity_having_equalities AS having_equalities,
    complexity_having_inequalities AS having_inequalities,
    complexity_order_by_columns AS order_by_columns,
    complexity_has_distinct AS has_distinct,
    complexity_has_limit AS has_limit,
    complexity_has_offset AS has_offset
FROM lensql.exercises
WHERE solutions <> '[]'
UNION ALL
SELECT
    NULL::integer AS exercise_id,
    id AS query_id,
    complexity_ctes AS ctes,
    complexity_set_operations AS set_operations,
    complexity_subqueries AS subqueries,
    complexity_max_subquery_depth AS max_subquery_depth,
    complexity_functions AS functions,
    complexity_aggregation_functions AS aggregation_functions,
    complexity_window_functions AS window_functions,
    complexity_distinct_column_references AS distinct_column_references,
    complexity_projections AS projections,
    complexity_projection_stars AS projection_stars,
    complexity_projections_operations AS projections_operations,
    complexity_table_references AS table_references,
    complexity_distinct_table_references AS distinct_table_references,
    complexity_join_and_or AS join_and_or,
    complexity_joins_arithmetic_operations AS joins_arithmetic_operations,
    complexity_joins_equalities AS joins_equalities,
    complexity_joins_inequalities AS joins_inequalities,
    complexity_joins_natural AS joins_natural,
    complexity_joins_inner AS joins_inner,
    complexity_joins_outer AS joins_outer,
    complexity_joins_self AS joins_self,
    complexity_joins_cross AS joins_cross,
    complexity_from_subqueries AS from_subqueries,
    complexity_where_and_or AS where_and_or,
    complexity_where_arithmetic_operations AS where_arithmetic_operations,
    complexity_where_equalities AS where_equalities,
    complexity_where_inequalities AS where_inequalities,
    complexity_group_by_columns AS group_by_columns,
    complexity_having_and_or AS having_and_or,
    complexity_having_equalities AS having_equalities,
    complexity_having_inequalities AS having_inequalities,
    complexity_order_by_columns AS order_by_columns,
    complexity_has_distinct AS has_distinct,
    complexity_has_limit AS has_limit,
    complexity_has_offset AS has_offset
FROM lensql.queries
WITH NO DATA;
CREATE UNIQUE INDEX ON fact_query_structure (exercise_id) WHERE exercise_id IS NOT NULL;
CREATE UNIQUE INDEX ON fact_query_structure (query_id) WHERE query_id IS NOT NULL;

CREATE MATERIALIZED VIEW fact_query_error AS
SELECT
    id AS occurrence_id,
    query_id,
    error_id
FROM lensql.has_error
WITH NO DATA;
CREATE UNIQUE INDEX ON fact_query_error (occurrence_id);

CREATE MATERIALIZED VIEW fact_message AS
SELECT
    id AS message_id,
    query_id,
    button,
    msg_idx,
    ts AS message_ts,
    feedback,
    feedback_ts
FROM lensql.messages
WITH NO DATA;
CREATE UNIQUE INDEX ON fact_message (message_id);

COMMIT;
