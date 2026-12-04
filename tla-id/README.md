# TLA-ID models

These are the TLA+ models behind the fixes in the tarodomain spec. They are written in
[TLA-ID](https://github.com/Taro-Teknologi-Indonesia/start-tla), which is TLA+ with Indonesian keywords
(`DAN`, `ATAU`, `SEMUA x DALAM S BERLAKU ...`). The TLA-ID compiler swaps each keyword for its TLA+ token
without moving any line, runs SANY and TLC, and prints TLC's report in Indonesian, with line numbers
that point at the `.tlaid` file.

## Requirements

- Java 11+ (`java -version`). On macOS: `brew install --cask temurin`
- Python 3.8+
- `make`, `curl` and `shasum`

`make cek` downloads the rest into `tools/`, which git ignores.

## The naming rule

A model `X` is `X.tlaid` plus its configs:

| File | Must |
| --- | --- |
| `X.tlaid` | the model |
| `X.cfgid` | **pass**: TLC finds no error. Every model has one. |
| `X_bug.cfgid` | **find a counterexample**: TLC reports an invariant, property or assert violated. Optional. |
| `X_bug_<name>.cfgid` | the same, for a model that shows more than one bug, one config per bug (`Compensation_bug_ids.cfgid`). Optional. |

A `_bug` config usually sets a constant that switches the model back to the behaviour the spec had
before the fix. Each `_bug` counterexample is the problem; the passing config is the fix. When a model
has several such constants, each `_bug` config flips one of them and keeps the rest as in `X.cfgid`.

A `_bug` config checks only the property the bug breaks, so any counterexample it finds is that bug,
not a slip such as a `TypeOK` violation. `X.cfgid` checks everything: `TypeOK` and every property.

`make cek` fails when any of these holds:
- `X.cfgid` finds an error.
- A `_bug` config finds no counterexample, which means the model no longer shows the bug.
- Either config stops TLC some other way (a parse error, a deadlock, a bad config).
- A config has no model of its name.
- A model has no `X.cfgid`.

Configs are `.cfgid`, TLA-ID's config format (`SPESIFIKASI`, `KONSTANTA`, `INVARIAN`, `PROPERTI`).
The compiler turns `X.cfgid` into `X.cfg` for TLC.

## Writing a model

- **Self-contained.** A model declares everything it uses, in one file. The compiler builds one folder,
  and every `.tlaid` here is a model with its own config, so there are no shared modules.
- **One action per atomic unit.** Writes the spec commits together (one transaction, one D1 batch) go
  in one action. Every other step is its own action, so a crash or another run can fall between them.
- **In-memory state lives in `local[w]`**, with `pc` naming the step. A crash resets `local[w]` and
  nothing else, so durable state lives in its own variables.
- **Delivery is at least once, in any order, bounded** by `MaxDeliveries`.
- **A `Finished` action** stutters once every run is idle and nothing can be delivered. TLC still
  reports a real deadlock, a run stuck mid-handler, as an error.
- **Fixes are constants**, so one model is both the spec as written (`_bug`) and the spec with the fix.
- **Bounds stay small**: two runs, two events, `MaxDeliveries` of 2. Interleaving bugs show up early.

## Running

```sh
cd tla-id
make cek                        # every model, both configs
make cek MODEL=SagaSave         # one model: SagaSave.cfgid, then SagaSave_bug.cfgid
make cek MODEL="SagaSave Cursor"
make urai MODEL=SagaSave        # parse only (SANY), no model checking
make help                       # all targets and variables
```

Each run prints one line per config:

```
ok   SagaSave: no error (1234 distinct states)
ok   SagaSave_bug: counterexample found (TLC exit 12, trace in .out/SagaSave_bug.log)
```

A model's `_bug` configs run after its `X.cfgid`: `X_bug.cfgid`, then each `X_bug_<name>.cfgid`.

TLC's full report for each config is kept in `.out/<config>.log`. When a config fails its
expectation, `make cek` prints that report too.

By default TLC runs with one worker and a fixed fingerprint function (`WORKERS=1`,
`TLC_FLAGS="-fp 1"`), so a counterexample is the same, step for step, on every run and every machine.
Raise `WORKERS` for a large model, for example `make cek MODEL=X WORKERS=auto`. The trace may then differ
from run to run.

`.tlaid-out/` holds the plain TLA+ the compiler generated (`X.tla`, `X.cfg`). Anyone can read it
without knowing TLA-ID, and the TLA+ VS Code extension opens it.

## Reading a counterexample

Take `.out/X_bug.log`. The lines that matter:

```
Kesalahan: Invarian EveryEventReflected dilanggar.
Kesalahan: Perilaku sampai titik ini adalah:
Keadaan 1: <Predikat awal>
DAN saga = [version BERNILAI 1, handled BERNILAI {}]
DAN ...

Keadaan 2: <Load baris 42, kolom 5 sampai baris 44, kolom 30, modul SagaSave>
DAN ...
```

| TLC prints | Meaning |
| --- | --- |
| `Kesalahan: Invarian N dilanggar.` | Invariant `N` is false in the last state of the trace. |
| `Kesalahan: Properti temporal dilanggar.` | A temporal property (`PROPERTI`) fails. The trace ends in a loop. |
| `Kesalahan: Perilaku sampai titik ini adalah:` / `... contoh penyangkal:` | The trace follows: the shortest behaviour that reaches the violation. |
| `Keadaan 1: <Predikat awal>` | State 1, which satisfies `Init`. |
| `Keadaan n: <A baris L, kolom C sampai ... modul M>` | State `n`, reached by taking action `A`, defined at that line and column of `M.tlaid`. |
| `Kembali ke keadaan k: <A ...>` | Liveness only: action `A` leads back to state `k`, so the behaviour can repeat forever without satisfying the property. |
| `DAN v = ...` | The value of variable `v` in that state. Values print in TLA-ID: `BENAR` / `SALAH` are TRUE / FALSE, and `BERNILAI` is `\|->` in a record. |

To read one, go state by state. Name each step's action, and note which variable it changed.
The action names in a model are chosen to read as the system's steps (`Load`, `Handle`, `Save`,
`Crash`, `Redeliver`). The trace is then the test script: who did what, in what order, and
where the crash or the late commit falls. The replay cases in `cases/replay/` are these traces written as test steps.

`make cek` reports in Indonesian. For the original English messages, check the generated TLA+ directly,
from `tla-id/`:

```sh
make cek MODEL=X       # first, to generate .tlaid-out/X.tla and X_bug.cfg
cd .tlaid-out && java -cp ../tools/tla2tools-1.7.4.jar tlc2.TLC -workers 1 -fp 1 -config X_bug.cfg X.tla
```

Line numbers are the same in both files, because the compiler keeps every line in place.

## Findings

One row per counterexample. The ID is the problem's ID in the spec plan, and Phase S2 of
`IMPLEMENTATION_PLAN.md` has the step that changes the spec text for it. A finding is *fix modeled*
when the model's `X.cfgid` passes with the fix; it is *fixed* once its spec-text step is done.

| ID | Problem | Model | `_bug` config | Invariant broken | Status |
| --- | --- | --- | --- | --- | --- |
| P1 | Lost saga update: two runs save the same saga, and the upsert drops one event's change | `SagaSave` | `SagaSave_bug` | `EveryProcessedEventReflected` | fixed (versioned save); spec text S2.1 |
| P2 | A saga step runs twice: a crash after dispatch, or a save conflict, resends its commands under new UUIDv7s | `SagaStep` | `SagaStep_bug` | `EachStepRunsAtMostOnce` | fixed (derived command IDs); spec text S2.2 |
| P3 | Eventual mode applies a command twice: a crash between the append and the repeat mark | `RepeatMark` | `RepeatMark_bug` | `EachCommandAppliedAtMostOnce` | fixed (one atomic write, publish after commit); spec text S2.3 |
| P4 | An event is stranded behind the catch-up cursor: IDs taken in one order, commits in the other | `Cursor` | `Cursor_bug` | `EveryCommittedEventDelivered` (a liveness property) | fixed (positions in commit order); spec text S2.4 |
| P5 | A repeated command gets no useful answer: the mark keeps no result | none | none | none | fixed (found in review, not by a model); spec text S2.5 |
| P7 | Compensation is lost: the stack is runtime only, so a saga loaded from the store has nothing to compensate | `Compensation` | `Compensation_bug` | `EveryFinishedStepCompensated` | fixed (stack saved as step names); spec text S2.8 |
| P8 | A resumed compensation skips a step: popped and saved one at a time, its commands' IDs restart at index 0 and collide with an earlier one | `Compensation` | `Compensation_bug_ids` | `EveryFinishedStepCompensated` | fixed (ID from the stack entry); spec text S2.8 |
| P9 | A failure overtakes the save of the step before it: step i+1 is dispatched before step i is saved, so its failure is handled on a saga without step i | `Compensation` | `Compensation_bug_early` | `EveryFinishedStepCompensated` | fixed (an early event is retried); spec text S2.9 |
| P10 | A saga applies an event twice: a crash, or a second delivery, between the save and the processed mark | `Compensation` | `Compensation_bug_mark` | `EachStepCompensatedAtMostOnce` | fixed (save and mark in one write); spec text S2.10 |
| P11 | A timeout fails a saga that has completed: the saga completes between the scheduler's query and its load, the SagaTimeout handler throws `SagaAlreadyCompletedError`, and §19.1 step 3 marks it FAILED | `Timeout` | `Timeout_bug_fail` | `EndsOnce` | fixed (a throw is logged, the saga left as it is); spec text S2.11 |
| P12 | A saga is compensated and completes: the timeout dispatches its first compensation before it saves COMPENSATING (§13.3 step 6), and a late last event completes the saga in between | `Timeout` | `Timeout_bug_claim` | `CompletedNotCompensated` | fixed (the timeout saves COMPENSATING first); spec text S2.11 |
| P13 | A late event restarts a timed-out saga: COMPENSATING + continueWhen runs the handler (§13.2), which dispatches the next step | `Timeout` | `Timeout_bug_late` | `NoRestart` | fixed (a late event registers its step and dispatches nothing forward); spec text S2.12 |
| P14 | A step that finishes after the saga failed is never undone: its late event hits a FAILED saga and is acked (§13.1 step 1) | `Timeout` | `Timeout_bug_after` | `EveryFinishedStepCompensated` | fixed (the late step's compensation is dispatched); spec text S2.12 |
| P15 | A failed attempt leaves a saga's command committed: the strong command a saga dispatches begins and commits a unit of work of its own, so its events stay when the outer attempt rolls back | `NestedStrong` | `NestedStrong_bug_own` | `NothingFromFailedAttempt` | fixed (a nested command joins the active unit of work); spec text S2.13 |
| P16 | A nested conflict drops the outer command's events: the nested pipeline's rollback discards the unit of work it shares with the outer command, it retries alone, and the outer commits the rest | `NestedStrong` | `NestedStrong_bug_retry` | `AllOrNothing` | fixed (a conflict inside an active unit of work goes to the outermost retry); spec text S2.13 |
| P17 | A saga step runs zero times: the nested command's mark is written outside the unit of work (§11.1 step 3), so after a rollback the retried attempt skips the command as a repeat | `NestedStrong` | `NestedStrong_bug_mark` | `SagaStepRunsOnce` | fixed (the mark is in the unit of work); spec text S2.13 |
| P18 | A strong-mode saga never reaches its next step: the saga handler dispatches before it saves (§13.3 steps 6 and 7), so the nested command's event reaches the saga before the save that would show it the step, and finds no saga (skipped, §13.3 step 4) or a step behind (early, P9). Saving first is not enough on D1, whose load reads only committed rows while the save waits in the batch | `StrongSaga` | `StrongSaga_bug_order`, `StrongSaga_bug_overlay` | `SagaCompletesWithC1` | fixed (inside a unit of work the handler saves first, and loads see the unit's own writes); spec text S2.14 |
| P19 | An early saga event is retried forever: when the step before it is never saved, the queue retries it until the platform drops it, and catch-up stops at it for good | none | none | none | fixed (found in review, not by a model: an early-event window, then a dead letter); spec text S2.15 |
| P20 | A compensation is lost or retried forever: a COMPENSATING saga times out with entries still on its stack (a run crashed, or a compensation failed). Rust and Go fail it without calling the handler, so those compensations never run; the spec resumes it on every run, so one that always fails is retried forever. v2.1.0's fix resumed it through the timeout handler, whose claim saves the saga on every run and so starts the window again: one that keeps failing retryably was still retried forever | `Timeout` | `Timeout_bug_drop`, `Timeout_bug_reclaim` | `NoCompensationLost`, `WindowMovesOnlyOnProgress` | fixed (resume within the saga type's `compensationWindow`, popping from the version loaded, with no claim and no timeout handler, so only a pop saves the saga; past the window, or on a non-retryable error, a versioned fail that keeps the unrun entries and a `SAGA_COMPENSATION_STUCK` dead letter); spec text S2.19, S2.20 |

P6 (tenant ID) was dropped: a tenant is the application's concern, not the framework's, so it has no row.

What the `Compensation` model also shows, with no row because nothing breaks:

- Popping the whole stack at once (`Pop = "all"`, §13.5's `getCompensationCommands`) also passes once
  the stack is stored, with either kind of command ID: the run saves only after it has dispatched
  every compensation, so a crash replays the same list under the same IDs. Popping one at a time is
  the design the plan chose; it needs P8's fix, popping all at once does not.
- P10 is not specific to compensation. Every saga handler has the gap; `SagaSave` and `SagaStep` don't
  show it because handling an event there adds it to a set, which is the same done twice.

What the `Timeout` model also shows:

- Two scheduler runs that overlap after a lease expires break nothing once P1's versioned save and
  P11–P14's fixes are in: the run that saves second conflicts, reloads, and finds the saga
  compensating or ended. The lease saves work; it isn't what keeps the saga correct. `Timeout.cfgid`
  reaches the overlap (the lease expires, a second run queries, and both load the saga) and passes.
- Every finding here comes from a late event or a saga that ends between the query and the load,
  not from the overlap. `Timeout_bug_fail` needs only one scheduler run.
- §19.1 step 2.5, a `RUNNING` saga whose type has no `compensateWhenSagaTimeout` (the scheduler
  calls `sagaStore.fail` directly), is not modeled. That `fail` has P11's race too; Step S2.11 decides it.
- P20: a compensation can fail (`MaxCompFails`), retryably or not, and the `compensationWindow` can
  run out (`Window = "runs-out"`). Giving up keeps the unrun entries in a `SAGA_COMPENSATION_STUCK`
  dead letter, so `NoCompensationLost` replaces `EveryFinishedStepCompensated` in `Timeout.cfgid`; it
  is the same invariant with the dead letter allowed for. `EndsOnce` still holds: giving up fails the
  saga only while it is active, with a versioned write, so the race of P11 doesn't come back. The
  fixed config does reach a give-up (a check that `stuck` stays empty fails), so the invariant isn't
  passing for want of one. Giving up reads and writes the saga in one step; in the system it is a
  reload and a versioned write, and a write in between makes the fail conflict, which the next run
  retries.
- The window runs from the saga's last save, so it can only run out if a run that makes no progress
  saves nothing. `Resume = "claim"` (v2.1.0 as written) sends the SagaTimeout of a `COMPENSATING`
  saga through the timeout handler, which saves a claim before it pops: `Timeout_bug_reclaim` finds
  that save (`WindowMovesOnlyOnProgress`). `Resume = "direct"` pops from the version the run loaded,
  and passes. `NoCompensationLost` holds either way: retrying forever loses nothing, it just never
  stops, which an invariant can't see; the ghost `idleSave` stands for it.
- The model keeps no version number. Each run has a `fresh` flag, which any other run's write clears,
  and a save by a run that isn't fresh conflicts. A version only grows, so this is P1's check, and the
  state space stays small enough for `MaxCrashes = 2`.

What the `NestedStrong` model also shows:

- §11.1 and §11.4 don't say what `UnitOfWork.begin()` does while a unit of work is active. A nested
  dispatch runs in a context scope of its own (§5.5), and the active unit of work lives in that
  storage, so a port can read it either way. `Nest = "own"` is the reading that gives P15.
- No setting makes the saga step run twice: P2's derived command IDs make the retried attempt's
  dispatch a repeat. With a fresh UUIDv7 per dispatch, P15 would run it twice.
- The saga's own versioned save (P1) conflicts inside C1's unit of work too. The model sends that
  conflict to C1's withRetry in every config, which is P16's fix applied to the saga handler: §13.3's
  reload and handle again can't run in place inside a unit of work it doesn't own.
- C1's own mark is written after its commit, as §11.1 says, and that is fine: nothing rolls back
  after the outermost commit. Only a nested command's mark has to move into the unit of work.

Of the models of Steps S1.6–S1.8, none ran clean: `Compensation` found P8–P10, `Timeout` found
P11–P14, and `NestedStrong` found P15–P17. Each passes with its fixes, in `X.cfgid`.

What the `StrongSaga` model also shows:

- Each bug config reaches both failures. `Init` starts with no saga (E1 starts it) or with one an
  earlier command started; TLC reports the shortest trace, the skipped event on a new saga, and the
  early event (a saga a step behind) is reachable in both `_bug` configs too. `StrongSaga.cfgid`
  reaches neither.
- An early event inside a unit of work fails the command for good: `withRetry` retries only
  conflicts (§11.5), and a retry would nest the same way. So in strong mode the fix has to stop the
  event from being early; retrying it, as eventual mode does (P9), can't help.
- With the fix, a conflict on a nested command's stream still reruns the whole attempt (P16), and the
  rerun completes the saga. The model has no other writer to the saga row: P1's versioned save
  covers that, in `SagaSave`.

## Toolchain pins

The Makefile pins both tools by version and sha256, and a download whose hash differs is rejected:

| Tool | Pin |
| --- | --- |
| TLA-ID compiler (`tlaid/tlaid.py`) | start-tla commit `8446ce1101a39797f23abc3fdb71e855ea04dcc0` |
| TLC (`tla2tools.jar`) | v1.7.4 |

TLC v1.7.4 is the last stable TLA+ release. The `v1.8.0` release is a pre-release whose jar is
re-uploaded in place, so the same URL serves different builds over time. To move a pin, change
`TLAID_REV` and `TLAID_SHA256` (or `TLC_VERSION` and `TLC_SHA256`) together in the Makefile.

## CI

`.github/workflows/tla-id.yml` runs `make cek` on every push and pull request. When it fails, the
logs in `.out/` are uploaded as the `tla-id-logs` artifact of the run.
