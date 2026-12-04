-- TaroDomain schema 0004 for SQLite, for spec v2.2.0 (§8.2, schema/model.json
-- revision 4). Applies on top of 0003_schema_revision.sql. Every statement
-- ends with a semicolon at the end of a line.

-- 4. Aggregate snapshots: source_type joins the primary key. Every read is
-- by source UUID and type, so two aggregate types that share a UUID keep
-- separate snapshots. SQLite cannot change a primary key in place, so the
-- table is rebuilt and every snapshot copied across.
CREATE TABLE tarodomain_snapshots_r4 (
  source_uuid TEXT NOT NULL,
  source_version INTEGER NOT NULL,
  source_type TEXT NOT NULL,
  data TEXT NOT NULL,
  metadata TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (source_uuid, source_type, source_version)
) WITHOUT ROWID;

INSERT INTO tarodomain_snapshots_r4 (source_uuid, source_version, source_type, data, metadata, created_at) SELECT source_uuid, source_version, source_type, data, metadata, created_at FROM tarodomain_snapshots;

DROP TABLE tarodomain_snapshots;

ALTER TABLE tarodomain_snapshots_r4 RENAME TO tarodomain_snapshots;

INSERT INTO tarodomain_schema_revision (revision, applied_at) VALUES (4, strftime('%Y-%m-%dT%H:%M:%fZ', 'now'));
