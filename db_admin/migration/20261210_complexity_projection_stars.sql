BEGIN;

ALTER TABLE lensql.queries ADD COLUMN IF NOT EXISTS complexity_projection_stars INTEGER;
ALTER TABLE lensql.exercises ADD COLUMN IF NOT EXISTS complexity_projection_stars INTEGER;

COMMIT;
