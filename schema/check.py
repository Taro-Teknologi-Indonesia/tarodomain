#!/usr/bin/env python3
"""Check schema/model.json, and the dialect files against it and columns.json.

    python3 schema/check.py                 # d1 and sqlite; postgres too when PGHOST is set
    python3 schema/check.py --require postgres
    python3 schema/check.py --write         # rewrite columns.json's tables (needs postgres)

Standard library only. PostgreSQL is reached through psql and the usual PG*
environment variables; the check creates a scratch database and drops it.

What it checks:
  1. File names: NNNN_<name>.sql, and the same names in every directory.
  2. Statements: each ends with a semicolon at the end of a line, and no
     comment line ends with one, so a port can split on that.
  3. Released files: every file's sha256 is in columns.json's "files", and
     matches. --write adds new files' hashes and never changes an old one.
  4. Tables: each directory, applied in order to an empty database, gives
     exactly the tables, columns, keys and indexes columns.json lists for
     that dialect.
  5. The model: schema/model.json is consistent with itself (kinds, position
     models, keys, indexes, defaults, revisions, required rows).
  6. Each directory against the model: the tables it gives are model.json's
     for its position model (d1 at-insert; sqlite and postgres sequenced),
     through MODEL_TYPES, the reference map from kind to type. The map is
     check.py's, not the spec's: an adapter picks its own.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
COLUMNS = os.path.join(HERE, "columns.json")
MODEL = os.path.join(HERE, "model.json")
DIALECTS = ["d1", "sqlite", "postgres"]
NAME = re.compile(r"^\d{4}_[a-z0-9]+(_[a-z0-9]+)*\.sql$")


class Failed(Exception):
    pass


# ---------------------------------------------------------------- files

def migration_files():
    names = {}
    for d in DIALECTS:
        path = os.path.join(HERE, d)
        names[d] = sorted(f for f in os.listdir(path) if f.endswith(".sql")) if os.path.isdir(path) else []
    errors = []
    for d, fs in names.items():
        if not fs:
            errors.append(f"{d}/: no .sql files")
        for f in fs:
            if not NAME.match(f):
                errors.append(f"{d}/{f}: name is not NNNN_<lowercase_words>.sql")
    every = sorted(set().union(*names.values()))
    for f in every:
        missing = [d for d in DIALECTS if f not in names[d]]
        if missing:
            errors.append(f"{f}: missing from {', '.join(d + '/' for d in missing)}")
    numbers = [f[:4] for f in every]
    for n in sorted(set(numbers)):
        if numbers.count(n) > 1:
            errors.append(f"number {n} is used by more than one name")
    return names, errors


def statements(path):
    """Split a file the way a port may: at each line that ends with ';'."""
    out, current, errors = [], [], []
    with open(path, encoding="utf-8") as fh:
        lines = fh.read().split("\n")
    for i, line in enumerate(lines, 1):
        stripped = line.rstrip()
        if stripped.lstrip().startswith("--"):
            if stripped.endswith(";"):
                errors.append(f"{path}:{i}: a comment line ends with ';'")
            continue
        if stripped:
            current.append(stripped)
        if stripped.endswith(";"):
            out.append("\n".join(current))
            current = []
    if current:
        errors.append(f"{path}: text after the last statement: {current[0]!r}")
    return out, errors


def sha256(path):
    with open(path, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


# ---------------------------------------------------------------- normalizing

def norm_where(text):
    if text is None:
        return None
    t = re.sub(r"\s+", " ", text.replace('"', "").strip().lower())
    while t.startswith("(") and t.endswith(")"):
        t = t[1:-1].strip()
    return t


def norm_default(text):
    """'[]'::jsonb -> '[]', ''::text -> ''. nextval(...) is autoincrement, not a default."""
    if text is None:
        return None
    t = text.strip()
    while True:
        u = re.sub(r"::[a-z][a-z0-9 ]*(\[\])?$", "", t)
        if u == t:
            break
        t = u
    if t.startswith("(") and t.endswith(")"):
        t = t[1:-1]
    return t


# ---------------------------------------------------------------- sqlite / d1

def introspect_sqlite(dialect, files):
    db = sqlite3.connect(":memory:", isolation_level=None)
    errors = []
    for f in files:
        path = os.path.join(HERE, dialect, f)
        stmts, errs = statements(path)
        errors += errs
        db.execute("BEGIN")
        for s in stmts:
            if not sqlite3.complete_statement(s):
                errors.append(f"{dialect}/{f}: not a complete statement: {s[:60]!r}")
                continue
            try:
                db.execute(s)
            except sqlite3.Error as e:
                raise Failed(f"{dialect}/{f}: {e}\n  in: {s}")
        db.execute("COMMIT")

    tables = {}
    rows = db.execute(
        "SELECT name, sql FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name"
    ).fetchall()
    for name, sql in rows:
        cols, pk = [], []
        for cid, cname, ctype, notnull, dflt, pkpos in db.execute(f"PRAGMA table_info('{name}')"):
            auto = bool(re.search(rf"\b{re.escape(cname)}\s+INTEGER\s+PRIMARY\s+KEY\s+AUTOINCREMENT\b", sql, re.I))
            cols.append({
                "name": cname,
                "type": ctype,
                "nullable": not (notnull or pkpos),
                "default": norm_default(dflt),
                "autoincrement": auto,
            })
            if pkpos:
                pk.append((pkpos, cname))
        unique, indexes = [], {}
        for _, iname, isunique, origin, partial in db.execute(f"PRAGMA index_list('{name}')"):
            icols = [r[2] for r in sorted(db.execute(f"PRAGMA index_info('{iname}')"))]
            if origin == "u":
                unique.append(icols)
            elif origin == "c":
                isql = db.execute("SELECT sql FROM sqlite_master WHERE name = ?", (iname,)).fetchone()[0]
                m = re.search(r"\bWHERE\b(.*)$", isql, re.I | re.S) if partial else None
                indexes[iname] = {"columns": icols, "where": norm_where(m.group(1)) if m else None,
                                  "unique": bool(isunique)}
        tables[name] = {"columns": cols, "primary_key": [c for _, c in sorted(pk)],
                        "unique": sorted(unique), "indexes": indexes}
    return tables, errors


# ---------------------------------------------------------------- postgres

def psql(db, sql, *extra):
    cmd = ["psql", "-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", db, *extra]
    r = subprocess.run(cmd, input=sql, capture_output=True, text=True)
    if r.returncode != 0:
        raise Failed(r.stderr.strip() or r.stdout.strip())
    return r.stdout


PG_COLUMNS = """
SELECT coalesce(json_agg(r ORDER BY r.t, r.n), '[]') FROM (
  SELECT c.relname AS t, a.attnum AS n, a.attname AS name,
         format_type(a.atttypid, a.atttypmod) AS type, a.attnotnull AS notnull,
         pg_get_expr(d.adbin, d.adrelid) AS dflt
  FROM pg_attribute a
  JOIN pg_class c ON c.oid = a.attrelid
  JOIN pg_namespace s ON s.oid = c.relnamespace
  LEFT JOIN pg_attrdef d ON d.adrelid = a.attrelid AND d.adnum = a.attnum
  WHERE s.nspname = 'public' AND c.relkind = 'r' AND a.attnum > 0 AND NOT a.attisdropped
) r;
"""

PG_CONSTRAINTS = """
SELECT coalesce(json_agg(r), '[]') FROM (
  SELECT c.relname AS t, con.contype AS kind,
         array(SELECT a.attname FROM unnest(con.conkey) WITH ORDINALITY k(n, o)
               JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.n
               ORDER BY k.o) AS cols
  FROM pg_constraint con
  JOIN pg_class c ON c.oid = con.conrelid
  JOIN pg_namespace s ON s.oid = c.relnamespace
  WHERE s.nspname = 'public' AND con.contype IN ('p', 'u')
) r;
"""

PG_INDEXES = """
SELECT coalesce(json_agg(r), '[]') FROM (
  SELECT t.relname AS t, i.relname AS name, x.indisunique AS isunique,
         array(SELECT a.attname FROM unnest(x.indkey::int2[]) WITH ORDINALITY k(n, o)
               JOIN pg_attribute a ON a.attrelid = x.indrelid AND a.attnum = k.n
               ORDER BY k.o) AS cols,
         pg_get_expr(x.indpred, x.indrelid) AS pred
  FROM pg_index x
  JOIN pg_class i ON i.oid = x.indexrelid
  JOIN pg_class t ON t.oid = x.indrelid
  JOIN pg_namespace s ON s.oid = t.relnamespace
  WHERE s.nspname = 'public'
    AND NOT EXISTS (SELECT 1 FROM pg_constraint con WHERE con.conindid = x.indexrelid)
) r;
"""


def introspect_postgres(files):
    errors = []
    for f in files:
        errors += statements(os.path.join(HERE, "postgres", f))[1]
    admin = os.environ.get("PGDATABASE", "postgres")
    scratch = f"tarodomain_schema_check_{os.getpid()}"
    psql(admin, f'DROP DATABASE IF EXISTS "{scratch}";\nCREATE DATABASE "{scratch}";\n')
    try:
        for f in files:
            psql(scratch, "", "--single-transaction", "-f", os.path.join(HERE, "postgres", f))
        q = lambda sql: json.loads(psql(scratch, sql, "-A", "-t"))
        cols, cons, idx = q(PG_COLUMNS), q(PG_CONSTRAINTS), q(PG_INDEXES)
    finally:
        psql(admin, f'DROP DATABASE IF EXISTS "{scratch}";\n')

    tables = {}
    for c in cols:
        t = tables.setdefault(c["t"], {"columns": [], "primary_key": [], "unique": [], "indexes": {}})
        dflt = c["dflt"]
        auto = bool(dflt and dflt.startswith("nextval("))
        t["columns"].append({
            "name": c["name"], "type": c["type"], "nullable": not c["notnull"],
            "default": None if auto else norm_default(dflt), "autoincrement": auto,
        })
    for c in cons:
        t = tables[c["t"]]
        if c["kind"] == "p":
            t["primary_key"] = c["cols"]
        else:
            t["unique"].append(c["cols"])
    for t in tables.values():
        t["unique"].sort()
    for i in idx:
        tables[i["t"]]["indexes"][i["name"]] = {"columns": i["cols"], "where": norm_where(i["pred"]),
                                               "unique": i["isunique"]}
    return tables, errors


# ---------------------------------------------------------------- columns.json

def per_dialect(value, dialect):
    """A key, unique list or index list given once, or per dialect as {dialect: value}."""
    if isinstance(value, dict):
        return value.get(dialect)
    return value


def expected(spec, dialect):
    tables = {}
    for name, t in spec["tables"].items():
        if dialect not in t.get("dialects", DIALECTS):
            continue
        cols = []
        for c in t["columns"]:
            if dialect not in c["type"]:
                continue
            cols.append({
                "name": c["name"], "type": c["type"][dialect],
                "nullable": per_dialect(c["nullable"], dialect),
                "default": per_dialect(c.get("default"), dialect),
                "autoincrement": per_dialect(c.get("autoincrement", False), dialect),
            })
        indexes = {}
        for i in t.get("indexes", []):
            if dialect in i.get("dialects", DIALECTS):
                indexes[i["name"]] = {"columns": i["columns"], "where": i.get("where"),
                                      "unique": i.get("unique", False)}
        tables[name] = {
            "columns": cols,
            "primary_key": per_dialect(t["primary_key"], dialect),
            "unique": sorted(per_dialect(t.get("unique", []), dialect) or []),
            "indexes": indexes,
        }
    return tables


def compare(dialect, want, got, source="columns.json"):
    errors = []
    for name in sorted(set(want) | set(got)):
        if name not in got:
            errors.append(f"{dialect}: table {name} is missing")
            continue
        if name not in want:
            errors.append(f"{dialect}: table {name} is not in {source}")
            continue
        w, g = want[name], got[name]
        wn, gn = [c["name"] for c in w["columns"]], [c["name"] for c in g["columns"]]
        if wn != gn:
            errors.append(f"{dialect}: {name} columns are {gn}, {source} says {wn}")
        gcols = {c["name"]: c for c in g["columns"]}
        for c in w["columns"]:
            gc = gcols.get(c["name"])
            if gc is None:
                continue
            for k in ("type", "nullable", "default", "autoincrement"):
                if c[k] != gc[k]:
                    errors.append(f"{dialect}: {name}.{c['name']} {k} is {gc[k]!r}, {source} says {c[k]!r}")
        for k in ("primary_key", "unique"):
            if w[k] != g[k]:
                errors.append(f"{dialect}: {name} {k} is {g[k]}, {source} says {w[k]}")
        for iname in sorted(set(w["indexes"]) | set(g["indexes"])):
            wi, gi = w["indexes"].get(iname), g["indexes"].get(iname)
            if wi != gi:
                errors.append(f"{dialect}: {name} index {iname} is {gi}, {source} says {wi}")
    return errors


def build_tables(got):
    """columns.json's tables from the introspected dialects (for --write)."""
    out = {}
    names = []
    for d in DIALECTS:
        for n in sorted(got[d]):
            if n not in names:
                names.append(n)
    for name in names:
        present = [d for d in DIALECTS if name in got[d]]
        t = {}
        if present != DIALECTS:
            t["dialects"] = present
        order, seen = [], {}
        for d in present:
            prev = [x["name"] for x in got[d][name]["columns"]]
            for i, c in enumerate(got[d][name]["columns"]):
                if c["name"] not in seen:
                    # Keep each dialect's order: insert after the column that precedes it there.
                    at = order.index(prev[i - 1]) + 1 if i > 0 else 0
                    order.insert(at, c["name"])
                    seen[c["name"]] = {}
                seen[c["name"]][d] = c
        t["columns"] = []
        for n in order:
            per = seen[n]
            col = {"name": n, "type": {d: c["type"] for d, c in per.items()}}
            for k, absent in (("nullable", None), ("default", None), ("autoincrement", False)):
                vals = {d: c[k] for d, c in per.items()}
                one = next(iter(vals.values()))
                v = one if all(x == one for x in vals.values()) else vals
                if v != absent:
                    col[k] = v
            t["columns"].append(col)
        for k in ("primary_key", "unique"):
            vals = {d: got[d][name][k] for d in present}
            first = vals[present[0]]
            t[k] = first if all(v == first for v in vals.values()) else vals
        if not t["unique"]:
            del t["unique"]
        idx = {}
        for d in present:
            for iname, i in sorted(got[d][name]["indexes"].items()):
                # One entry per definition: a name whose columns differ between dialects gets one per variant.
                key = json.dumps([iname, i["columns"], i["where"], i["unique"]])
                e = idx.setdefault(key, {"name": iname, "columns": i["columns"], "dialects": []})
                if i["where"]:
                    e["where"] = i["where"]
                if i["unique"]:
                    e["unique"] = True
                e["dialects"].append(d)
        t["indexes"] = []
        for e in idx.values():
            if e["dialects"] == present:
                del e["dialects"]
            t["indexes"].append(e)
        out[name] = t
    return out


# ---------------------------------------------------------------- model.json

KINDS = ["uuid", "text", "int64", "autonumber", "timestamp", "epoch_ms", "json"]
POSITION_MODELS = ["at-insert", "sequenced"]
MODEL_OF = {"d1": "at-insert", "sqlite": "sequenced", "postgres": "sequenced"}
_LITE = {"uuid": "TEXT", "text": "TEXT", "int64": "INTEGER", "autonumber": "INTEGER",
         "timestamp": "TEXT", "epoch_ms": "INTEGER", "json": "TEXT"}
MODEL_TYPES = {
    "d1": _LITE,
    "sqlite": _LITE,
    "postgres": {"uuid": "uuid", "text": "text", "int64": "bigint", "autonumber": "bigint",
                 "timestamp": "timestamp with time zone", "epoch_ms": "bigint", "json": "jsonb"},
}
WHERE = re.compile(r"^([a-z_]+) is null$")


def per_model(value, pm):
    """A value given once, or per position model as {model: value}."""
    if isinstance(value, dict) and set(value) <= set(POSITION_MODELS) and value:
        return value.get(pm)
    return value


def in_model(entry, pm):
    return pm in entry.get("position_models", POSITION_MODELS)


def model_tables(model, pm):
    """model.json's tables under one position model: columns with a plain kind and nullability."""
    out = {}
    for name, t in model["tables"].items():
        if not in_model(t, pm):
            continue
        out[name] = {
            "columns": [{"name": c["name"], "kind": per_model(c["kind"], pm),
                         "nullable": per_model(c["nullable"], pm), "default": c.get("default")}
                        for c in t["columns"] if in_model(c, pm)],
            "primary_key": per_model(t["primary_key"], pm),
            "unique": per_model(t.get("unique", []), pm) or [],
            "indexes": [i for i in t.get("indexes", []) if in_model(i, pm)],
        }
    return out


def default_fits(kind, v):
    if kind == "text":
        return isinstance(v, str)
    if kind in ("int64", "epoch_ms"):
        return isinstance(v, int) and not isinstance(v, bool)
    if kind == "json":
        return True
    return False  # uuid, timestamp and autonumber have no default


def check_model(model):
    errors = []
    E = errors.append
    if sorted(model.get("kinds", {})) != sorted(KINDS):
        E(f"model: kinds are {sorted(model.get('kinds', {}))}, check.py knows {sorted(KINDS)}")
    if sorted(model.get("position_models", {})) != sorted(POSITION_MODELS):
        E(f"model: position_models are {sorted(model.get('position_models', {}))}, check.py knows {POSITION_MODELS}")

    revs = [r["revision"] for r in model.get("revisions", [])]
    if revs != list(range(1, len(revs) + 1)):
        E(f"model: revisions are {revs}, not 1, 2, 3 … in order")
    last = len(revs)
    named = set()  # revisions some table, column or required row names

    def marks(where, entry):
        for pm in entry.get("position_models", []):
            if pm not in POSITION_MODELS:
                E(f"model: {where} names position model {pm!r}")
        if "position_models" in entry and not entry["position_models"]:
            E(f"model: {where} has an empty position_models")
        for key in ("revision", "key_revision"):
            r = entry.get(key)
            if r is None:
                continue
            if not isinstance(r, int) or not 2 <= r <= last:
                E(f"model: {where} {key} {r!r} is not one of revisions 2–{last}")
            named.add(r)

    for name, t in model["tables"].items():
        if not name.startswith("tarodomain_"):
            E(f"model: table {name} does not start with tarodomain_")
        marks(name, t)
        seen = set()
        for c in t["columns"]:
            where = f"{name}.{c['name']}"
            if c["name"] in seen:
                E(f"model: {where} is listed twice")
            seen.add(c["name"])
            marks(where, c)
            if "revision" in c and "revision" in t:
                E(f"model: {where} has a revision and so does its table")
            for k in ("kind", "nullable"):
                v = c.get(k)
                if isinstance(v, dict) and not set(v) <= set(POSITION_MODELS):
                    E(f"model: {where} {k} is given for {sorted(v)}, not position models")
            for pm in POSITION_MODELS:
                if not in_model(c, pm):
                    continue
                kind, nullable = per_model(c["kind"], pm), per_model(c["nullable"], pm)
                if kind not in KINDS:
                    E(f"model: {where} kind {kind!r} under {pm} is not a kind")
                if not isinstance(nullable, bool):
                    E(f"model: {where} nullable under {pm} is not true or false")
                if kind == "autonumber" and nullable:
                    E(f"model: {where} is autonumber and nullable under {pm}")
                if "default" in c and kind in KINDS and not default_fits(kind, c["default"]):
                    E(f"model: {where} default {c['default']!r} does not suit kind {kind}")
        for pm in POSITION_MODELS:
            if not in_model(t, pm):
                continue
            mt = model_tables(model, pm)[name]
            cols = {c["name"]: c for c in mt["columns"]}
            pk = mt["primary_key"]
            if not pk:
                E(f"model: {name} has no primary key under {pm}")
            for key, label in [(pk or [], "primary key")] + [(u, "unique key") for u in mt["unique"]] \
                    + [(i["columns"], f"index {i['name']}") for i in mt["indexes"]]:
                for col in key:
                    if col not in cols:
                        E(f"model: {name} {label} names {col}, not a column under {pm}")
            for col in pk or []:
                if col in cols and cols[col]["nullable"]:
                    E(f"model: {name}.{col} is in the primary key and nullable under {pm}")
            autos = [c["name"] for c in mt["columns"] if c["kind"] == "autonumber"]
            if autos and autos != pk:
                E(f"model: {name} autonumber {autos} is not the whole primary key under {pm}")
            inames = [i["name"] for i in mt["indexes"]]
            for n in set(inames):
                if inames.count(n) > 1:
                    E(f"model: {name} index {n} is listed twice under {pm}")
            for i in mt["indexes"]:
                if "where" in i:
                    m = WHERE.match(i["where"])
                    if not m or m.group(1) not in cols or not cols[m.group(1)]["nullable"]:
                        E(f"model: {name} index {i['name']} where {i['where']!r} is not '<nullable column> is null' under {pm}")
        for i in t.get("indexes", []):
            marks(f"{name} index {i['name']}", i)

    for r in model.get("revisions", [])[1:]:
        for target in r.get("fills", {}):
            tname, _, col = target.partition(".")
            tname = tname.split(" ")[0]
            t = model["tables"].get(tname)
            if t is None or (col and col not in [c["name"] for c in t["columns"]]):
                E(f"model: revision {r['revision']} fills {target!r}, not a table or column")
    for row in model.get("required_rows", []):
        where = f"required row in {row.get('table')}"
        marks(where, row)
        t = model["tables"].get(row.get("table"))
        if t is None:
            E(f"model: {where}: no such table")
            continue
        for col in row.get("row", {}):
            if col not in [c["name"] for c in t["columns"]]:
                E(f"model: {where} names column {col}")
    for r in range(2, last + 1):
        if r not in named:
            E(f"model: revision {r} is named by no table, column, key or required row")
    return errors


def sql_default(kind, v):
    """A model default as the normalized SQL text introspection gives."""
    if v is None:
        return None
    if kind == "json":
        return "'" + json.dumps(v, separators=(",", ":")).replace("'", "''") + "'"
    if isinstance(v, str):
        return "'" + v.replace("'", "''") + "'"
    return str(v)


def from_model(model, dialect):
    """The tables a dialect directory must give, from model.json through MODEL_TYPES."""
    types, tables = MODEL_TYPES[dialect], {}
    for name, t in model_tables(model, MODEL_OF[dialect]).items():
        tables[name] = {
            "columns": [{"name": c["name"], "type": types[c["kind"]], "nullable": c["nullable"],
                         "default": sql_default(c["kind"], c["default"]),
                         "autoincrement": c["kind"] == "autonumber"} for c in t["columns"]],
            "primary_key": t["primary_key"],
            "unique": sorted(t["unique"]),
            "indexes": {i["name"]: {"columns": i["columns"], "where": i.get("where"), "unique": False}
                        for i in t["indexes"]},
        }
    return tables


# ---------------------------------------------------------------- main

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--require", action="append", default=[], choices=["postgres"],
                    help="fail instead of skipping when this dialect can't be reached")
    ap.add_argument("--write", action="store_true", help="rewrite columns.json's tables and add new files' hashes")
    args = ap.parse_args()

    names, errors = migration_files()
    with open(COLUMNS, encoding="utf-8") as fh:
        spec = json.load(fh)
    with open(MODEL, encoding="utf-8") as fh:
        model = json.load(fh)
    model_errors = check_model(model)
    errors += model_errors
    if not model_errors:
        print(f"model: {len(model['tables'])} tables, revision {len(model['revisions'])}, consistent")

    hashes = spec.setdefault("files", {})
    for d in DIALECTS:
        for f in names[d]:
            key, h = f"{d}/{f}", sha256(os.path.join(HERE, d, f))
            if key not in hashes:
                if args.write:
                    hashes[key] = h
                else:
                    errors.append(f"{key}: not in columns.json files (run with --write to add it)")
            elif hashes[key] != h:
                errors.append(f"{key}: changed since it was recorded. A released file never changes: add the next numbered file instead")
    for key in hashes:
        d, f = key.split("/", 1)
        if f not in names.get(d, []):
            errors.append(f"{key}: recorded in columns.json but gone")

    pg = bool(shutil.which("psql")) and bool(os.environ.get("PGHOST"))
    if not pg and ("postgres" in args.require or args.write):
        errors.append("postgres: needs psql and PGHOST (and PGUSER, PGPASSWORD as needed)")

    got = {}
    for d in DIALECTS:
        if d == "postgres" and not pg:
            print("postgres: skipped (no psql or PGHOST)")
            continue
        try:
            got[d], errs = introspect_postgres(names[d]) if d == "postgres" else introspect_sqlite(d, names[d])
        except Failed as e:
            errors.append(f"{d}: applying the files failed: {e}")
            continue
        errors += errs

    if args.write and not errors:
        spec["tables"] = build_tables(got)
        with open(COLUMNS, "w", encoding="utf-8") as fh:
            json.dump(spec, fh, indent=2)
            fh.write("\n")
        print("columns.json written")

    for d in got:
        errs = compare(d, expected(spec, d), got[d])
        errors += errs
        if not errs:
            print(f"{d}: {len(got[d])} tables match columns.json")
        if not model_errors:
            errs = compare(d, from_model(model, d), got[d], "model.json")
            errors += errs
            if not errs:
                print(f"{d}: {len(got[d])} tables match model.json ({MODEL_OF[d]})")

    for e in errors:
        print("FAIL", e, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
