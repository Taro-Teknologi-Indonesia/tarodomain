# Cases

The tests every TaroDomain port must have, one ID each, in [`cases.json`](cases.json). The spec says what a port does; this list says how a port shows it does it. Each port writes the tests in its own language and test framework, and its build checks them against this list.

Every case is written out as a Gherkin scenario in [`conformance/features/`](../conformance/features/), tagged with its ID, such as `@saga-store.stale-save-conflicts`. The scenario is what a port implements: its setup, its action and the results the test must find. `check.py` fails unless every case has exactly one scenario and every case tag names a listed case.

## The list

`cases.json` is JSON, so every port reads it with its standard library. Each case has:

| Field | |
|---|---|
| `id` | `<area>.<name>`, lower-case kebab: `saga-store.stale-save-conflicts`. Areas are the parts of the spec: `event-store`, `saga-store`, `pipeline`, `saga`, `timeout`, `http` … and `replay`. |
| `kind` | `contract` or `replay`. |
| `sections` | The README sections the case covers, as `§13.3`. |
| `problems` | The plan's problems it guards against (`P1` … `P20`, `Schema`), if any. |
| `summary` | What the test sets up and what it must find. With the sections, enough to write the test. |
| `only` | When present, the case applies only to a port that has one of these scopes (the list's `only` says what each means: `sequencer`, `wake-up-bus`). Absent: every port. |
| `model`, `bug_configs` | Replay cases: the TLA-ID model and the `_bug` configs whose counterexample the case replays, when it came from a model. |
| `file` | Replay cases: the steps written out, in `replay/`, when they are. |

**Contract cases** test one interface or rule: a store against a real database, a pipeline or a saga handler with real stores. **Replay cases** run a TLA-ID counterexample (or, for P5 and P19, the scenario found in review) as a test: the same actors, the same steps, the crash or the late commit where the trace has it, and the result the fix must give. A replay case passes on a port with the fix and would fail without it.

## Driving a replay

A replay file gives the actors, a setup, and a table of steps in the order the counterexample takes them, then the result the fix must give and what happens without it. To run the steps in that order, a test needs to hold a run between two steps and to crash one:

- **Real stores.** The runs share one database, as in production, so the race is on real rows and keys.
- **Hold a run** with a wrapper around the store or bus it calls, which waits on a latch before or after a method (`sagaStore.load`, `sagaStore.save`, `UnitOfWork.commit` …) until the test releases it. Two runs on two tasks or threads, each held where the table says, give the interleaving.
- **Crash a run** with the same wrapper, which throws an error nothing in the framework catches, at the step the table says. The run's memory is gone; what it committed stays. A redelivery is the test handing the same event, or the same command with the same ID, to a new run.

A replay that needs no concurrency (P4, or P2's crash) runs its steps one after another, with no threads.

## The rule for a port

**A port's build checks its tests against the scenarios: it fails when a scenario whose case applies to the port has no test, or when a test names a case that has no scenario.** Since every case has exactly one scenario, a port that passes has a test for every case.

- A test names its case by the ID, exactly, in its name or in an annotation the port's build can read, for example `#[case("saga-store.stale-save-conflicts")]` or `test("saga-store.stale-save-conflicts", …)`. One test may name several cases, and one case may have several tests.
- The port reads the list and the scenarios through its `spec/` submodule (`spec/cases/cases.json`, `spec/conformance/features/`), so moving the submodule to a new tag brings in the new cases, and the build fails until they have tests.
- The port's build collects the IDs its tests name and compares them with the scenarios' case tags, in its own language. A case with `only` applies to a port that has one of those scopes; a port with the PostgreSQL provider, for example, has `sequencer` and `wake-up-bus`. The spec checks only itself: it can't see a port's tests.

## Changing the list

- **An ID keeps its meaning.** A case's summary may be made clearer; a case that tests something different gets a new ID.
- **Adding a case** is a minor change to the spec, since every port must then test it. **Removing one** happens in a major release, and the changelog says so.
- A spec change that adds or changes a rule adds its cases, each with its scenario, in the same step, and a TLA-ID counterexample adds its replay case beside its Findings row. A clearer summary changes its scenario in the same commit.

`python3 cases/check.py` checks the list itself: unique, well-formed IDs, every section, problem, model, bug config and replay file it names exists, and every case has exactly one scenario. CI runs it on every push.
