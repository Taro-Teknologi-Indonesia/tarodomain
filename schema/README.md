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
| `0002_saga_version_result.sql` | For spec v2.0.0: `sagas.version` (P1), `sagas.compensations` (P7) and `processed_commands.result` (P5). On SQLite and PostgreSQL also the `event-position` counter row the Sequencer locks (P4). |
| `0003_schema_revision.sql` | For spec v2.2.0: `tarodomain_schema_revision`, one row per revision of [`model.json`](model.json) the database is at, so an adapter can read a database's revision whichever migration tool applied it. Inserts revisions 1, 2 and 3. |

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

## columns.json and check.py

[`columns.json`](columns.json) is the schema after the last file, in a form a program reads: each table's columns in order, with the type per dialect, nullability, default and whether the database numbers it, then the primary key, unique keys and indexes. Its `conventions` say how each value is written. It also records every file's sha256, which is how a changed released file is caught.

[`check.py`](check.py) applies each directory, file by file and split at the semicolons, to an empty database (D1 and SQLite in memory, PostgreSQL through `psql`), and compares the result with `columns.json`. It also checks that [`model.json`](model.json) is consistent with itself, and compares each directory's tables with the model under that directory's position model (D1 at-insert, SQLite and PostgreSQL sequenced), through a map from kind to type that is check.py's own, not the spec's. It needs only Python 3:

```
python3 schema/check.py                         # d1 and sqlite; postgres too when PGHOST is set
PGHOST=localhost PGUSER=postgres PGPASSWORD=postgres python3 schema/check.py --require postgres
```

CI runs it on every push, with PostgreSQL 16 ([`schema.yml`](../.github/workflows/schema.yml)).

**Adding a file:** write the same `NNNN_<name>.sql` in all three directories, then run `python3 schema/check.py --write` with PostgreSQL reachable. It records the new files' hashes and rewrites `tables` from what the databases now hold. Read the diff of `columns.json`: it is the schema change as a reviewer sees it. `--write` never changes a recorded hash.

## A port's schema test

Every port has a schema test that reads `columns.json` through its `spec/` submodule (`spec/schema/columns.json`), so moving the submodule to a new tag is what brings a schema change into the port. The test applies the port's migrations to an empty database, reads back the tables, and compares them with the entries for its dialect, using the same rules as `check.py`: a column is in a dialect when its `type` names it, and `nullable`, `default` and `autoincrement` may be given per dialect. It parses the file with its standard library's JSON reader.

The only differences it allows are in `allowed_extras`: Serverpod's `id` column, which Serverpod adds to every table it creates. A Serverpod port checks the `postgres` entries with the Serverpod types of the spec's §27.2: `id` is `dead_letters.id`, stands in for `events.seq`, and on every other table is skipped, with the listed primary key checked as a unique key instead.
