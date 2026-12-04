-- TaroDomain schema 0003 for D1, for spec v2.2.0 (§27, schema/model.json
-- revision 3). Applies on top of 0002_saga_version_result.sql. Every
-- statement ends with a semicolon at the end of a line.

-- 12. Which revisions of schema/model.json the database is at: one row per
-- revision applied, whichever migration tool applied it, so any adapter can
-- read it without knowing another adapter's tool. This file is revision 3.
-- Revisions 1 and 2 were applied by 0001 and 0002, before the record
-- existed, so their rows get the time this file runs.
CREATE TABLE IF NOT EXISTS tarodomain_schema_revision (
  revision INTEGER PRIMARY KEY,
  applied_at TEXT NOT NULL
) WITHOUT ROWID;

INSERT INTO tarodomain_schema_revision (revision, applied_at) VALUES (1, strftime('%Y-%m-%dT%H:%M:%fZ', 'now')), (2, strftime('%Y-%m-%dT%H:%M:%fZ', 'now')), (3, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
