#!/usr/bin/env python3
"""Check cases/cases.json, or a port's tests against it.

    python3 cases/check.py                      # the list itself
    python3 cases/check.py --tested IDS [--offers sequencer,wake-up-bus]

The first form checks that IDs are unique and well formed, that every
section exists in README.md, every problem in the plan's list, every
TLA-ID model and bug config in tla-id/, and every replay file in cases/.

The second form is for a port's build: IDS is a file with the case IDs the
port's tests name, one per line ('-' for stdin). It fails when a case that
applies to the port has no test, or a test names a case that isn't listed.
--offers names the `only` scopes the port has. Standard library only.
"""

import argparse
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ID = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*\.[a-z0-9]+(-[a-z0-9]+)*$")
PROBLEMS = {f"P{n}" for n in range(1, 20)} | {"Schema"}


def load():
    with open(os.path.join(HERE, "cases.json"), encoding="utf-8") as fh:
        return json.load(fh)


def sections():
    found = set()
    with open(os.path.join(ROOT, "README.md"), encoding="utf-8") as fh:
        for line in fh:
            m = re.match(r"^#{2,4} (\d+(?:\.\d+)*)\.? ", line)
            if m:
                found.add("§" + m.group(1))
    return found


def check_list(doc):
    errors, seen = [], set()
    known = sections()
    scopes = set(doc.get("only", {}))
    for i, c in enumerate(doc["cases"]):
        cid = c.get("id", f"#{i}")
        where = f"{cid}:"
        if not ID.match(cid):
            errors.append(f"{where} ID is not <area>.<name> in lower-case kebab")
        if cid in seen:
            errors.append(f"{where} listed twice")
        seen.add(cid)
        if c.get("kind") not in ("contract", "replay"):
            errors.append(f"{where} kind is not contract or replay")
        if (c.get("kind") == "replay") != cid.startswith("replay."):
            errors.append(f"{where} replay cases, and only they, are in the replay area")
        if not c.get("sections"):
            errors.append(f"{where} no sections")
        for s in c.get("sections", []):
            if s not in known:
                errors.append(f"{where} {s} is not a section of README.md")
        for p in c.get("problems", []):
            if p not in PROBLEMS:
                errors.append(f"{where} {p} is not a known problem")
        if not c.get("summary"):
            errors.append(f"{where} no summary")
        for o in c.get("only", []):
            if o not in scopes:
                errors.append(f"{where} only names {o}, which isn't in the list's only")
        if c.get("kind") == "replay":
            model = c.get("model")
            if model and not os.path.exists(os.path.join(ROOT, "tla-id", model + ".tlaid")):
                errors.append(f"{where} tla-id/{model}.tlaid doesn't exist")
            for b in c.get("bug_configs", []):
                if not os.path.exists(os.path.join(ROOT, "tla-id", b + ".cfgid")):
                    errors.append(f"{where} tla-id/{b}.cfgid doesn't exist")
            if c.get("file") and not os.path.exists(os.path.join(HERE, c["file"])):
                errors.append(f"{where} cases/{c['file']} doesn't exist")
    return errors


def check_port(doc, ids_path, offers):
    if ids_path == "-":
        lines = sys.stdin.read().split("\n")
    else:
        with open(ids_path, encoding="utf-8") as fh:
            lines = fh.read().split("\n")
    tested = {l.strip() for l in lines if l.strip()}
    listed = {c["id"]: c for c in doc["cases"]}
    errors = []
    for cid in sorted(tested - set(listed)):
        errors.append(f"{cid}: a test names it, but it isn't in cases.json")
    for cid, c in sorted(listed.items()):
        applies = not c.get("only") or any(o in offers for o in c["only"])
        if applies and cid not in tested:
            errors.append(f"{cid}: no test ({', '.join(c['sections'])})")
    return errors


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--tested", help="file of case IDs a port's tests name, one per line, or - for stdin")
    ap.add_argument("--offers", default="", help="comma-separated `only` scopes the port has")
    args = ap.parse_args()
    doc = load()
    errors = check_list(doc)
    if args.tested and not errors:
        errors = check_port(doc, args.tested, {o for o in args.offers.split(",") if o})
    for e in errors:
        print("FAIL", e, file=sys.stderr)
    if not errors:
        print(f"{len(doc['cases'])} cases" + (", every applicable one tested" if args.tested else ", list OK"))
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
