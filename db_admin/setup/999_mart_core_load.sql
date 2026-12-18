-- Docker sorts setup files lexically. Run after the 80/81 seed scripts.
-- Rerun this file alone after source changes. Refresh blocks readers.
BEGIN ISOLATION LEVEL REPEATABLE READ;
CALL mart_core.refresh();
COMMIT;
