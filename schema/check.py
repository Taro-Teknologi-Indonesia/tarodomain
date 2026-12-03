#!/usr/bin/env python3
"""Check schema/ against schema/columns.json.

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


def compare(dialect, want, got):
    errors = []
    for name in sorted(set(want) | set(got)):
        if name not in got:
            errors.append(f"{dialect}: table {name} is missing")
            continue
        if name not in want:
            errors.append(f"{dialect}: table {name} is not in columns.json")
            continue
        w, g = want[name], got[name]
        wn, gn = [c["name"] for c in w["columns"]], [c["name"] for c in g["columns"]]
        if wn != gn:
            errors.append(f"{dialect}: {name} columns are {gn}, columns.json says {wn}")
        gcols = {c["name"]: c for c in g["columns"]}
        for c in w["columns"]:
            gc = gcols.get(c["name"])
            if gc is None:
                continue
            for k in ("type", "nullable", "default", "autoincrement"):
                if c[k] != gc[k]:
                    errors.append(f"{dialect}: {name}.{c['name']} {k} is {gc[k]!r}, columns.json says {c[k]!r}")
        for k in ("primary_key", "unique"):
            if w[k] != g[k]:
                errors.append(f"{dialect}: {name} {k} is {g[k]}, columns.json says {w[k]}")
        for iname in sorted(set(w["indexes"]) | set(g["indexes"])):
            wi, gi = w["indexes"].get(iname), g["indexes"].get(iname)
            if wi != gi:
                errors.append(f"{dialect}: {name} index {iname} is {gi}, columns.json says {wi}")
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

    for e in errors:
        print("FAIL", e, file=sys.stderr)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
