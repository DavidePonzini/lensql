/*
    NOTES:
    - Prevent deletion of values if they are associated with a query.
*/

BEGIN;

-- Drop existing schema if exists ------------------------------------------------------------------------------
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'lensql') THEN
        EXECUTE format('ALTER SCHEMA lensql RENAME TO lensql_bak_%s', TO_CHAR(NOW(), 'YYYYMMDD_HH24MISS'));
    END IF;
END $$;

-- Create schema -----------------------------------------------------------------------------------------------
CREATE SCHEMA lensql;

GRANT USAGE ON SCHEMA lensql TO lensql;
ALTER DEFAULT PRIVILEGES IN SCHEMA lensql GRANT ALL ON TABLES TO lensql;
ALTER DEFAULT PRIVILEGES IN SCHEMA lensql GRANT ALL ON SEQUENCES TO lensql;

SET search_path TO lensql;

-- Function to generate random alphanumeric IDs ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION generate_alphanumeric_id(n int)
RETURNS text AS $$
DECLARE
    chars constant text := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    result text := '';
BEGIN
    IF n <= 0 THEN
        RAISE EXCEPTION 'Length must be positive';
    END IF;

    SELECT string_agg(
        substr(chars, (random()*35)::int + 1, 1),
        ''
    )
    INTO result
    FROM generate_series(1, n);

    RETURN result;
END;
$$ LANGUAGE plpgsql IMMUTABLE;

-- Tables -------------------------------------------------------------------------------------------------------

CREATE TABLE users (
    username VARCHAR(255) PRIMARY KEY,
    password_hash VARCHAR(255) NOT NULL,
    school VARCHAR(255) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,  -- allows to deactivate users without deleting them
    is_teacher BOOLEAN NOT NULL DEFAULT FALSE,
    is_admin BOOLEAN NOT NULL DEFAULT FALSE,
    registration_ts TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    experience INTEGER NOT NULL DEFAULT 0,
    coins INTEGER NOT NULL DEFAULT 50,
    ai_generation_credits INTEGER NOT NULL DEFAULT 0 CHECK (ai_generation_credits >= 0),
    can_use_ai BOOLEAN NOT NULL DEFAULT TRUE,
    last_search_path TEXT DEFAULT NULL
);

CREATE TABLE navigation_logs(
    id SERIAL PRIMARY KEY,
    username VARCHAR(255) NOT NULL REFERENCES users(username) ON UPDATE CASCADE ON DELETE CASCADE,
    url TEXT NOT NULL,
    event VARCHAR(50) NOT NULL,  -- e.g. 'PAGE_VISIT', 'FOCUS', 'UNFOCUS', 'CLOSE'
    ts TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


CREATE TABLE badges (
    username VARCHAR(255) NOT NULL REFERENCES users(username) ON UPDATE CASCADE ON DELETE CASCADE,
    badge VARCHAR(255) NOT NULL,        -- e.g. 'name.level' (in this way we can keep ts of each level achieved)
    ts TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (username, badge)
);

CREATE TABLE user_unique_queries (
    username VARCHAR(255) NOT NULL REFERENCES users(username) ON UPDATE CASCADE ON DELETE CASCADE,
    query_hash TEXT NOT NULL,

    PRIMARY KEY (username, query_hash)
);

CREATE TABLE activities (
    id TEXT PRIMARY KEY DEFAULT generate_alphanumeric_id(8),
    name VARCHAR(255) NOT NULL,
    description TEXT NOT NULL DEFAULT '',
    activity TEXT DEFAULT NULL,
    domain VARCHAR(255) DEFAULT NULL,
    search_path TEXT NOT NULL DEFAULT 'public',
    dbms VARCHAR(255) NOT NULL,
    activity_start_ts TIMESTAMPTZ DEFAULT NULL,
    activity_end_ts TIMESTAMPTZ DEFAULT NULL
);

CREATE TABLE activity_members (
    username VARCHAR(255) NOT NULL REFERENCES users(username) ON UPDATE CASCADE ON DELETE CASCADE,
    activity_id TEXT NOT NULL REFERENCES activities(id) ON UPDATE CASCADE ON DELETE CASCADE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_owner BOOLEAN NOT NULL DEFAULT FALSE,
    joined_ts TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    PRIMARY KEY (username, activity_id)
);


CREATE TABLE exercises (
    id SERIAL PRIMARY KEY,
    activity_id TEXT NOT NULL REFERENCES activities(id) ON UPDATE CASCADE ON DELETE CASCADE,
    is_hidden BOOLEAN NOT NULL DEFAULT TRUE,
    title VARCHAR(255) NOT NULL,
    request TEXT NOT NULL,
    solutions TEXT NOT NULL DEFAULT '[]',  -- JSON array of solution strings
    complexity_ctes INTEGER,
    complexity_set_operations INTEGER,
    complexity_subqueries INTEGER,
    complexity_max_subquery_depth INTEGER,
    complexity_functions INTEGER,
    complexity_aggregation_functions INTEGER,
    complexity_window_functions INTEGER,
    complexity_distinct_column_references INTEGER,
    complexity_projections INTEGER,
    complexity_projection_stars INTEGER,
    complexity_projections_operations INTEGER,
    complexity_table_references INTEGER,
    complexity_distinct_table_references INTEGER,
    complexity_join_and_or INTEGER,
    complexity_joins_arithmetic_operations INTEGER,
    complexity_joins_equalities INTEGER,
    complexity_joins_inequalities INTEGER,
    complexity_joins_natural INTEGER,
    complexity_joins_inner INTEGER,
    complexity_joins_outer INTEGER,
    complexity_joins_self INTEGER,
    complexity_joins_cross INTEGER,
    complexity_from_subqueries INTEGER,
    complexity_where_and_or INTEGER,
    complexity_where_arithmetic_operations INTEGER,
    complexity_where_equalities INTEGER,
    complexity_where_inequalities INTEGER,
    complexity_group_by_columns INTEGER,
    complexity_having_and_or INTEGER,
    complexity_having_equalities INTEGER,
    complexity_having_inequalities INTEGER,
    complexity_order_by_columns INTEGER,
    complexity_has_distinct BOOLEAN,
    complexity_has_limit BOOLEAN,
    complexity_has_offset BOOLEAN,
    created_by VARCHAR(255) REFERENCES users(username) ON UPDATE CASCADE ON DELETE SET NULL, -- allows to keep exercises even if the creator is deleted
    created_ts TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    generation_difficulty INTEGER DEFAULT NULL,
    generation_error INTEGER DEFAULT NULL
);

CREATE TABLE learning_objectives (
    id VARCHAR(255) NOT NULL PRIMARY KEY
);

CREATE TABLE has_learning_objective (
    exercise_id INTEGER NOT NULL REFERENCES exercises(id) ON UPDATE CASCADE ON DELETE CASCADE,
    objective_id VARCHAR(255) NOT NULL REFERENCES learning_objectives(id) ON UPDATE CASCADE ON DELETE CASCADE,

    PRIMARY KEY (exercise_id, objective_id)
);

CREATE TABLE query_batches (
    id SERIAL PRIMARY KEY,
    username VARCHAR(255) REFERENCES users(username) ON UPDATE CASCADE ON DELETE CASCADE,
    ts TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    exercise_id INTEGER NOT NULL REFERENCES exercises(id) ON UPDATE CASCADE ON DELETE CASCADE,
    ip_address INET
);

CREATE TABLE queries (
    id SERIAL PRIMARY KEY,
    batch_id INTEGER NOT NULL REFERENCES query_batches(id) ON UPDATE CASCADE ON DELETE CASCADE,
    query TEXT NOT NULL,
    search_path TEXT DEFAULT NULL,
    success BOOLEAN,        -- supports NULL for queries that are not executed (e.g. when checking solutions in particular cases)
    result TEXT DEFAULT NULL,
    query_type VARCHAR(50) NOT NULL,
    query_goal VARCHAR(255) DEFAULT NULL,
    complexity_ctes INTEGER,
    complexity_set_operations INTEGER,
    complexity_subqueries INTEGER,
    complexity_max_subquery_depth INTEGER,
    complexity_functions INTEGER,
    complexity_aggregation_functions INTEGER,
    complexity_window_functions INTEGER,
    complexity_distinct_column_references INTEGER,
    complexity_projections INTEGER,
    complexity_projection_stars INTEGER,
    complexity_projections_operations INTEGER,
    complexity_table_references INTEGER,
    complexity_distinct_table_references INTEGER,
    complexity_join_and_or INTEGER,
    complexity_joins_arithmetic_operations INTEGER,
    complexity_joins_equalities INTEGER,
    complexity_joins_inequalities INTEGER,
    complexity_joins_natural INTEGER,
    complexity_joins_inner INTEGER,
    complexity_joins_outer INTEGER,
    complexity_joins_self INTEGER,
    complexity_joins_cross INTEGER,
    complexity_from_subqueries INTEGER,
    complexity_where_and_or INTEGER,
    complexity_where_arithmetic_operations INTEGER,
    complexity_where_equalities INTEGER,
    complexity_where_inequalities INTEGER,
    complexity_group_by_columns INTEGER,
    complexity_having_and_or INTEGER,
    complexity_having_equalities INTEGER,
    complexity_having_inequalities INTEGER,
    complexity_order_by_columns INTEGER,
    complexity_has_distinct BOOLEAN,
    complexity_has_limit BOOLEAN,
    complexity_has_offset BOOLEAN,
    ts TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- solutions attempted by students
CREATE TABLE exercise_solutions (
    id INTEGER NOT NULL REFERENCES queries(id) ON UPDATE CASCADE ON DELETE CASCADE PRIMARY KEY,
    is_correct BOOLEAN,
    solution_ts TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE query_context_columns (
    id SERIAL PRIMARY KEY,
    query_id INTEGER NOT NULL REFERENCES queries(id) ON UPDATE CASCADE ON DELETE CASCADE,
    schema_name TEXT NOT NULL,
    table_name TEXT NOT NULL,
    column_name TEXT NOT NULL,
    column_type TEXT NOT NULL,
    numeric_precision INTEGER,
    numeric_scale INTEGER,
    foreign_key_schema TEXT DEFAULT NULL,
    foreign_key_table TEXT DEFAULT NULL,
    foreign_key_column TEXT DEFAULT NULL,
    is_nullable BOOLEAN NOT NULL,

    UNIQUE (query_id, schema_name, table_name, column_name)
);

CREATE TABLE query_context_columns_unique (
    id SERIAL PRIMARY KEY,
    query_id INTEGER NOT NULL REFERENCES queries(id) ON UPDATE CASCADE ON DELETE CASCADE,
    schema_name TEXT NOT NULL,
    table_name TEXT NOT NULL,
    constraint_type VARCHAR(32) NOT NULL,
    columns TEXT[] NOT NULL
);

CREATE TABLE query_context_functions (
    id SERIAL PRIMARY KEY,
    query_id INTEGER NOT NULL REFERENCES queries(id) ON UPDATE CASCADE ON DELETE CASCADE,
    schema_name TEXT NOT NULL,
    function_name TEXT NOT NULL,
    arguments TEXT[] NOT NULL,
    return_type TEXT NOT NULL,
    kind TEXT NOT NULL,

    UNIQUE (query_id, schema_name, function_name, arguments)
);

CREATE TABLE has_error(
    id SERIAL PRIMARY KEY,
    query_id INTEGER NOT NULL REFERENCES queries(id) ON UPDATE CASCADE ON DELETE CASCADE,
    error_id INTEGER NOT NULL,
    details TEXT[] DEFAULT NULL,
    message TEXT NOT NULL CHECK (LENGTH(BTRIM(message)) > 0)
);

CREATE TABLE errors(
    id INTEGER PRIMARY KEY,
    category VARCHAR(255) NOT NULL,
    subcategory VARCHAR(255) NOT NULL,
    name VARCHAR(255) NOT NULL
);

CREATE TABLE messages (
    id SERIAL PRIMARY KEY,
    query_id INTEGER NOT NULL REFERENCES queries(id) ON UPDATE CASCADE ON DELETE CASCADE,
    answer TEXT NOT NULL,
    button VARCHAR(255) NOT NULL,
    msg_idx INTEGER NOT NULL,
    ts TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    feedback BOOLEAN DEFAULT NULL,
    feedback_ts TIMESTAMPTZ DEFAULT NULL
);

COMMIT;
