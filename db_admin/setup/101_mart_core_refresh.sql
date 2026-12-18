-- Full rebuild. Call in a fresh REPEATABLE READ transaction (see 999).
CREATE OR REPLACE PROCEDURE mart_core.refresh()
LANGUAGE plpgsql
SET search_path = pg_catalog, mart_core
AS $$
BEGIN
    IF current_setting('transaction_isolation') NOT IN ('repeatable read', 'serializable') THEN
        RAISE EXCEPTION 'Run mart_core.refresh() in a REPEATABLE READ transaction';
    END IF;

    REFRESH MATERIALIZED VIEW mart_core.dim_user;
    REFRESH MATERIALIZED VIEW mart_core.dim_activity;
    REFRESH MATERIALIZED VIEW mart_core.dim_exercise;
    REFRESH MATERIALIZED VIEW mart_core.dim_error;
    REFRESH MATERIALIZED VIEW mart_core.dim_query;
    REFRESH MATERIALIZED VIEW mart_core.dim_query_batch;
    REFRESH MATERIALIZED VIEW mart_core.dim_activity_membership;
    REFRESH MATERIALIZED VIEW mart_core.fact_query_intermediate;
    REFRESH MATERIALIZED VIEW mart_core.fact_query_submission;
    REFRESH MATERIALIZED VIEW mart_core.fact_query_structure;
    REFRESH MATERIALIZED VIEW mart_core.fact_query_error;
    REFRESH MATERIALIZED VIEW mart_core.fact_message;
END;
$$;
REVOKE EXECUTE ON PROCEDURE mart_core.refresh() FROM PUBLIC;
