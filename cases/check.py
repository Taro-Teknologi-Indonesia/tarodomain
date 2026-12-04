#!/usr/bin/env python3
"""Check cases/cases.json and the scenarios that write it out.

    python3 cases/check.py

Checks that IDs are unique and well formed, that every section exists in
README.md, every problem in the plan's list, every TLA-ID model and bug
config in tla-id/, and every replay file in cases/; and that the Gherkin in
conformance/features/ covers the list: every case has exactly one scenario,
tagged with its ID, and every case tag names a listed case.

It checks the spec only. Each port checks its own tests against the
scenarios in its own build (cases/README.md). Standard library only.
"""

import argparse
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ID = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*\.[a-z0-9]+(-[a-z0-9]+)*$")
PROBLEMS = {f"P{n}" for n in range(1, 21)} | {"Schema"}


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


FEATURES = os.path.join(ROOT, "conformance", "features")


def scenarios(doc):
    """Map each case ID to the scenario tagged with it, as "file:line", and
    return the problems: a case with no scenario or two, a scenario with two
    case tags, a case tag that isn't listed. A case tag is a tag with a case
    ID's form; @strong and @eventual have none."""
    errors, found, listed = [], {}, {c["id"] for c in doc["cases"]}
    for name in sorted(os.listdir(FEATURES)):
        if not name.endswith(".feature"):
            continue
        tags = []
        with open(os.path.join(FEATURES, name), encoding="utf-8") as fh:
            for n, line in enumerate(fh, 1):
                text, where = line.strip(), f"features/{name}:{n}"
                if text.startswith("@"):
                    tags += [t[1:] for t in text.split() if ID.match(t[1:])]
                elif re.match(r"^Scenario( Outline)?:", text):
                    if len(tags) > 1:
                        errors.append(f"{where}: a scenario names one case, it names {', '.join(tags)}")
                    for cid in tags:
                        if cid not in listed:
                            errors.append(f"{where}: @{cid} isn't in cases.json")
                        elif cid in found:
                            errors.append(f"{where}: @{cid} already has a scenario at {found[cid]}")
                        else:
                            found[cid] = where
                    tags = []
                elif text and not text.startswith("#"):
                    tags = []
    for cid in sorted(listed - set(found)):
        errors.append(f"{cid}: no scenario in conformance/features/")
    return found, errors


def main():
    argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter).parse_args()
    doc = load()
    errors = check_list(doc)
    errors += scenarios(doc)[1]
    for e in errors:
        print("FAIL", e, file=sys.stderr)
    if not errors:
        print(f"{len(doc['cases'])} cases, each with a scenario, list OK")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
