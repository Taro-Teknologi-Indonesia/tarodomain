-- TaroDomain schema 0002, for spec v2.0.0 (§9.2, §14.1, §28.1, §24.3).
-- Applies on top of 0001_init.sql. Adds columns only: no table is rebuilt
-- and no existing row loses data. Every statement ends with a semicolon at
-- the end of a line.

-- Event positions (§24.3, P4): nothing to do. 0001 already keys
-- tarodomain_events by `position INTEGER PRIMARY KEY AUTOINCREMENT`, and D1
-- has one writer, so key order is commit order.

-- 7. Saga row version (§9.1, §9.2, P1). Every save, complete and fail bumps
-- it, and a save writes only WHERE version = expectedVersion. A saga saved
-- before 0002 has been saved at least once, so it starts at 1.
ALTER TABLE tarodomain_sagas ADD COLUMN version INTEGER NOT NULL DEFAULT 1;

-- 7. The stored compensation stack (§9.2, §13.5, P7): a JSON array of step
-- names, oldest first. Before 0002 the stack was not stored, so a saga
-- saved before it starts with an empty stack.
ALTER TABLE tarodomain_sagas ADD COLUMN compensations TEXT NOT NULL DEFAULT '[]';

-- 9. The first run's result (§14.1, P5): JSON of the command ID and each
-- appended event's ID, type, stream ID and version. NULL on marks written
-- before 0002, which have no stored result.
ALTER TABLE tarodomain_processed_commands ADD COLUMN result TEXT;

-- Tenant (§28.1, P6). NULL is no tenant. An event carries its command's
-- tenant, a stream the tenant of its first event, a saga the tenant of the
-- event that started it.
ALTER TABLE tarodomain_events ADD COLUMN tenant_id TEXT;
ALTER TABLE tarodomain_streams ADD COLUMN tenant_id TEXT;
ALTER TABLE tarodomain_sagas ADD COLUMN tenant_id TEXT;
