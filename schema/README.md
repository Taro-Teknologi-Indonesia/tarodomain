# Schema

[`model.json`](model.json) is the TaroDomain schema, the same for every database. It names every table, column, key and index, and gives each column a **kind** rather than a database type. Each provider's adapter, such as tarodomain-rust's sqlx or Cloudflare crate or tarodomain-go-postgres, turns the model into tables of its database: it picks a type for each kind, writes its own migrations, and implements the stores against them. The spec's §27 summarizes the model. This file is the guide to writing an adapter.

An adapter reads everything here through its `spec/` submodule, at `spec/schema/model.json`, with its standard library's JSON reader. Moving the submodule to a new tag is what brings a schema change into the adapter.

## What model.json holds

| Key | What it says |
|---|---|
| `conventions` | How each value in the file is written |
| `kinds` | The seven kinds and the rule each one keeps: `uuid`, `text`, `int64`, `autonumber`, `timestamp`, `epoch_ms`, `json` |
| `position_models` | The two ways a store gives events their positions: `at-insert` and `sequenced` |
| `revisions` | Each revision in order: the spec version it came with, what it adds, and how rows saved before it are filled in (`fills`) |
| `required_rows` | Rows a database must hold from a given revision on: the `event-position` counter, and one `schema_revision` row per revision |
| `tables` | Each table's columns in order, with each column's `kind`, `nullable`, `default` and `revision`, then `primary_key`, `unique` and `indexes` |

A `kind`, `nullable`, `primary_key` or `unique` value that differs between the position models is given as `{"at-insert": …, "sequenced": …}`. A `position_models` list on a table, column or index means it exists only under those models. A column's `default` is a JSON value of its kind; a `json` column's default is the document itself (`[]`).

## Writing an adapter

1. **Pick the position model** (§27.3). If the database has one writer at a time, so that insert order is commit order, use `at-insert`. Otherwise use `sequenced`, which needs a Sequencer (§24.4.1) and the `counters` table. Read the model's tables through that model: skip what is marked for the other one, and take the value given for this one.
2. **Pick a type for each kind** that keeps the kind's rule. A `uuid` or `timestamp` stored as text must be written exactly as its rule says, because text comparison is what keeps order and equality. An `autonumber` must never be reused, so on SQLite or D1 that means `AUTOINCREMENT`, not a plain `INTEGER PRIMARY KEY`, which can reuse the highest key after a delete. The types the existing adapters use are below, as examples.
3. **Use the names as given.** Tables, columns and indexes keep `model.json`'s names, so another adapter, a schema test or a person reading the database sees the same tables whatever wrote them. Index names are free, but keeping the model's costs nothing.
4. **Write one migration per revision**, in the adapter's own migration tool and folder, applied in order. Each one also inserts its revision's row into `tarodomain_schema_revision`, in the same transaction as its change. The first migration of a new adapter may cover several revisions at once, as long as it inserts a row for each. It must also fill rows saved before each revision the way that revision's `fills` says.
5. **A released migration never changes.** A database that has applied it won't apply it again, so a change would reach new databases only, and old and new databases would differ without anyone noticing. A fix, or the next revision, is the adapter's next migration.
6. **Write the required rows** with the revision that requires them: under the `sequenced` model, revision 2's `event-position` counter starts at the highest position, or 0.
7. **Implement `initialize()`** (§24.1) to apply the revisions the adapter has and the database lacks. Before applying anything, it joins the database as below.
8. **Write the schema test** (below).

### Joining a database

An adapter checks a database before using it if the database already has tables the adapter's own migrations didn't create. Another adapter, in any language, may have made them:

1. Read the highest `revision` in `tarodomain_schema_revision`. A revision newer than the adapter knows stops it with `SCHEMA_MISMATCH` (§22.2). A database with TaroDomain tables but no `tarodomain_schema_revision` is from before revision 3: it is at revision 2 when `tarodomain_sagas.version` exists, and at 1 otherwise. Revision 3's migration then inserts the rows for 1, 2 and 3.
2. Read back the tables and compare them with `model.json` at that revision, through the adapter's own map from kind to type and its position model. A missing or extra table or column, or a different type, nullability, key or index, stops it with `SCHEMA_MISMATCH`, naming the table and column.
3. If they match, apply the revisions the database lacks, as `initialize()` does.

Two adapters can share one database when their type maps and position models agree, for example a Rust and a Go adapter for PostgreSQL that both store `uuid` as `uuid`. When they don't, the check above refuses to start, and each needs its own database. The adapters' migration tools keep their own bookkeeping tables (`_sqlx_migrations`, `d1_migrations` …). An adapter reads only `tarodomain_schema_revision`, never another tool's table.

### The schema test

Every adapter has a schema test that reads `spec/schema/model.json`:

- **Matches the model** (`schema.matches-model`): apply the adapter's migrations to an empty database, read back the tables, and compare them with the model under the adapter's position model through its type map: the same tables, columns in order, kinds through the map, nullability, defaults, primary keys, unique keys and indexes.
- **Records each revision** (`schema.records-revision`): after the migrations, `tarodomain_schema_revision` has a row for every revision.
- **Fills older rows** (`schema.fills-older-rows`): rows written at an earlier revision read back after the later ones as `fills` says.
- **Keeps each kind's rule** (`schema.kind-encodings`): a `uuid` or `timestamp` stored as text is written as its rule says.
- **Refuses a mismatched database** (`schema.refuses-unknown-revision`, `schema.refuses-mismatched-table`): joining a database at a newer revision, or one whose tables differ, stops with `SCHEMA_MISMATCH`.

The test parses `model.json` with the standard library's JSON reader and applies the same rules as [`check.py`](check.py): see its `model_tables` and `from_model`.

## Types the existing adapters use

These are examples, not rules: an adapter may pick any types that keep each kind's rule.

| Kind | D1 and SQLite | PostgreSQL | Serverpod |
|---|---|---|---|
| `uuid` | `TEXT` | `uuid` | `uuid` (`UuidValue`) |
| `text` | `TEXT` | `text` | `text` (`String`) |
| `int64` | `INTEGER` | `bigint` | `bigint` (`int`) |
| `autonumber` | `INTEGER PRIMARY KEY AUTOINCREMENT` | `bigserial` | Serverpod's `id` |
| `timestamp` | `TEXT` (`strftime('%Y-%m-%dT%H:%M:%fZ', 'now')`) | `timestamptz` | `timestamp without time zone`, in UTC (`DateTime`) |
| `epoch_ms` | `INTEGER` | `bigint` | `bigint` (`int`) |
| `json` | `TEXT` | `jsonb` | `json` |

| Adapter | Position model |
|---|---|
| D1 | at-insert |
| SQLite, PostgreSQL, Serverpod | sequenced |

- **D1 and SQLite:** `WITHOUT ROWID` on tables whose key isn't an autonumber. `ON CONFLICT DO NOTHING/UPDATE` for idempotent inserts. On D1, `db.batch(stmts)` is the atomic multi-statement write.
- **Serverpod** creates the tables from its model files, so it gets the types its model types map to. Every Serverpod table also has an `id bigserial` primary key: on `dead_letters` it is the model's `id`, on `events` it stands in for `seq`, and on every other table it is an extra column, and the model's primary key is a unique key instead. Its schema test allows that column. Because of the extra column and the different timestamp type, a Serverpod database cannot be shared with a plain PostgreSQL adapter.

## Deprecated: the dialect directories, columns.json and check.py

`d1/`, `sqlite/` and `postgres/` hold SQL migrations for those three databases, and [`columns.json`](columns.json) lists the tables they give, with a type for each database. They were the schema before `model.json`. They stay, kept in step with the model, until every port's adapters ship their own migrations and their schema tests read `model.json`. Then they go (plan Step S5.7). Don't start a new adapter on them.

| File | Change |
|---|---|
| `0001_init.sql` | Revision 1: the schema as of spec v1.0.0. Copied byte for byte from tarodomain-rust. |
| `0002_saga_version_result.sql` | Revision 2, for spec v2.0.0: `sagas.version` (P1), `sagas.compensations` (P7) and `processed_commands.result` (P5). On SQLite and PostgreSQL also the `event-position` counter row the Sequencer locks (P4). |
| `0003_schema_revision.sql` | Revision 3, for spec v2.2.0: `tarodomain_schema_revision`, one row per revision of [`model.json`](model.json) the database is at, so an adapter can read a database's revision whichever migration tool applied it. Inserts revisions 1, 2 and 3. |
| `0004_snapshot_key.sql` | Revision 4, for spec v2.2.0: `source_type` joins the `tarodomain_snapshots` primary key (§8.2). D1 and SQLite rebuild the table, keeping every snapshot. |

The rules they follow are the ones above for an adapter's migrations. The files are named `NNNN_<what_it_does>.sql` and applied in number order, each once. A released file never changes, and `columns.json` records every file's sha256 to catch one that does. Each statement ends with a semicolon at the end of a line, and no comment line does, so a port can split a file into statements without parsing SQL. Until they go, a port that copies them puts them in its migrations folder unchanged, for example `crates/tarodomain-cloudflare/migrations/` for D1.

[`check.py`](check.py) checks all of it. It checks that `model.json` is consistent with itself. It applies each directory to an empty database (D1 and SQLite in memory, PostgreSQL through `psql`) and compares the result with `columns.json`. It also compares the result with `model.json` under that directory's position model, through a map from kind to type that is check.py's own, not the spec's. It needs only Python 3:

```
python3 schema/check.py                         # d1 and sqlite; postgres too when PGHOST is set
PGHOST=localhost PGUSER=postgres PGPASSWORD=postgres python3 schema/check.py --require postgres
```

CI runs it on every push, with PostgreSQL 16 ([`schema.yml`](../.github/workflows/schema.yml)).

**A new revision**, while the directories exist, is the next revision in `model.json` and the same `NNNN_<name>.sql` in all three directories. Write both, then run `python3 schema/check.py --write` with PostgreSQL reachable. It records the new files' hashes and rewrites `columns.json`'s `tables` from what the databases now hold, and never changes a recorded hash. Read the diffs of `model.json` and `columns.json`: together they are the schema change as a reviewer sees it.
