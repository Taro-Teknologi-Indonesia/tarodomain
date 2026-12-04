-- TaroDomain schema 0004 for PostgreSQL, for spec v2.2.0 (§8.2,
-- schema/model.json revision 4). Applies on top of 0003_schema_revision.sql.
-- The same change as d1/0004_snapshot_key.sql, in place. Every statement
-- ends with a semicolon at the end of a line.

-- 4. Aggregate snapshots: source_type joins the primary key. Every read is
-- by source UUID and type, so two aggregate types that share a UUID keep
-- separate snapshots. Every snapshot is kept.
ALTER TABLE tarodomain_snapshots DROP CONSTRAINT tarodomain_snapshots_pkey;

ALTER TABLE tarodomain_snapshots ADD PRIMARY KEY (source_uuid, source_type, source_version);

INSERT INTO tarodomain_schema_revision (revision, applied_at) VALUES (4, now());
