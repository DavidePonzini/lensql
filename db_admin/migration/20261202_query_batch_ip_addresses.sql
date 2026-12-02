-- Apply to existing installations before deploying the updated server.
ALTER TABLE lensql.query_batches ADD COLUMN IF NOT EXISTS ip_address INET;
