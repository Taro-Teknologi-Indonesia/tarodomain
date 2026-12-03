# Schema

The SQL every TaroDomain store runs on, one directory per database dialect. The spec's §27 describes these tables. These files define them, and a port's tables must match them.

| Directory | Database | Used by |
|---|---|---|
| `d1/` | Cloudflare D1 | the Cloudflare provider (§24.3) |
| `sqlite/` | SQLite | a port's SQLite store |
| `postgres/` | PostgreSQL 16 or later | the PostgreSQL provider (§24.4) |

## File naming

`NNNN_<what_it_does>.sql`: a four-digit number, then a short lowercase name joined with underscores. The files of a directory are applied in number order, each once, and a database records which ones it has applied. The same number means the same change in every directory: `0002` adds the same columns to D1, SQLite and PostgreSQL, each in that dialect's types.

| File | Change |
|---|---|
| `0001_init.sql` | The schema as of spec v1.0.0. Copied byte for byte from tarodomain-rust. |
| `0002_saga_version_result_tenant.sql` | For spec v2.0.0: `sagas.version` (P1), `sagas.compensations` (P7), `processed_commands.result` (P5), and `tenant_id` on events, streams and sagas (P6). On SQLite and PostgreSQL also the `event-position` counter row the Sequencer locks (P4). |

Each file's statements end with a semicolon at the end of a line, so a port can split a file into statements without parsing SQL.

## A released file never changes

Once a tag contains a file, it stays byte for byte the same. A database that has already applied it won't apply it again, so a change to it would reach new databases only, and old and new databases would differ without anyone noticing. Fix a mistake, or change the schema, by adding the next numbered file. Every directory gets that number, even a dialect the change doesn't affect, where the file says so in a comment.

## What a port copies

A port copies the files into its own migrations folder unchanged, keeping their names, and pins the spec version it copied them from (its `spec/` submodule). It updates them only by moving that pin and copying the new files.

| Port's store | Copies | Into (tarodomain-rust, for example) |
|---|---|---|
| D1 | `d1/` | `crates/tarodomain-cloudflare/migrations/` |
| SQLite | `sqlite/` | `crates/tarodomain-sqlx/migrations/sqlite/` |
| PostgreSQL | `postgres/` | `crates/tarodomain-sqlx/migrations/postgres/` |

A port whose framework creates the tables itself, such as Serverpod, copies no files. Its schema test checks the tables it creates against these files instead (Step S3.3).
