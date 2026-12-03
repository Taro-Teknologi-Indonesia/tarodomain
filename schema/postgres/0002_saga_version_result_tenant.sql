-- TaroDomain schema 0002 for PostgreSQL, for spec v2.0.0 (§9.2, §14.1,
-- §28.1, §24.4.1). Applies on top of 0001_init.sql. The same change as
-- d1/0002_saga_version_result_tenant.sql in PostgreSQL types, plus the
-- counter row. Every statement ends with a semicolon at the end of a line.

-- Event positions (§24.4.1, P4): 0001 already has them. `seq` (BIGSERIAL)
-- is insert order, and `position` (BIGINT UNIQUE, NULL until the Sequencer
-- gives it) is commit order, with a partial index on the rows WHERE
-- position IS NULL. Existing events keep the positions the Sequencer gave
-- them, and any still NULL get theirs from it in insert order.

-- The Sequencer takes the `event-position` counter row FOR UPDATE, so the
-- row must exist. A database that has none yet starts after its highest
-- position.
INSERT INTO tarodomain_counters (name, value) SELECT 'event-position', COALESCE(MAX(position), 0) FROM tarodomain_events ON CONFLICT (name) DO NOTHING;

-- 7. Saga row version (§9.1, §9.2, P1). A saga saved before 0002 has been
-- saved at least once, so it starts at 1.
ALTER TABLE tarodomain_sagas ADD COLUMN version BIGINT NOT NULL DEFAULT 1;

-- 7. The stored compensation stack (§9.2, §13.5, P7): a JSON array of step
-- names, oldest first. A saga saved before 0002 starts with an empty stack.
ALTER TABLE tarodomain_sagas ADD COLUMN compensations JSONB NOT NULL DEFAULT '[]'::jsonb;

-- 9. The first run's result (§14.1, P5). NULL on marks written before 0002.
ALTER TABLE tarodomain_processed_commands ADD COLUMN result JSONB;

-- Tenant (§28.1, P6). An opaque string, NULL for no tenant.
ALTER TABLE tarodomain_events ADD COLUMN tenant_id TEXT;
ALTER TABLE tarodomain_streams ADD COLUMN tenant_id TEXT;
ALTER TABLE tarodomain_sagas ADD COLUMN tenant_id TEXT;
