# P1 · Lost saga update

| | |
|---|---|
| Case | `replay.p1-two-events-one-saga` |
| Model | [`tla-id/SagaSave.tlaid`](../../tla-id/SagaSave.tlaid), counterexample from `SagaSave_bug.cfgid` |
| Invariant | `EveryProcessedEventReflected`: every event marked processed is in the saga |
| Spec | §9.1 versioned save, §13.3 steps 2 and 7 and **On a conflict** |

Two runs of the saga handler load one saga at the same time, each handles a different event, and both save. Without the fix the second save overwrites the first, and the first event, already marked processed, is lost from the saga for good.

## Actors

- **Run A** and **Run B**: two `SagaEventHandler` runs outside any unit of work, as two queue consumers are (§10.5). Both use the same saga store and processed-events store, on a real database.
- **The saga type** `ParallelSaga`: `steps = ["collect"]`, and `stepOf` maps both `PaymentCaptured` and `StockReserved` to `collect`, so neither event is ever early (§13.3). Each `continueWhen` handler appends its event's name to `state.received` and returns no commands.

## Setup

One saga, `ParallelSaga` / `S`: `RUNNING`, version 1, `state.received = []`, `currentStep = null`, no marks. Two events with `correlationId = S`: `PaymentCaptured` (**E1**) and `StockReserved` (**E2**).

## Steps

| # | Actor | Does | Afterwards |
|---|---|---|---|
| 1 | A | Receives E1. Step 1: E1 isn't marked. | |
| 2 | B | Receives E2. Step 1: E2 isn't marked. | |
| 3 | A | Step 2: loads S. | A holds version 1, `received = []` |
| 4 | B | Step 2: loads S. | B holds version 1, `received = []` |
| 5 | A | Handles E1; step 7: saves with `expectedVersion = 1` and marks E1, in one write. | stored: version 2, `received = ["PaymentCaptured"]`; E1 marked |
| 6 | B | Handles E2; step 7: saves with `expectedVersion = 1`. | **conflict**: `OPTIMISTIC_CONCURRENCY`; nothing written, E2 not marked |
| 7 | B | Inside its `withRetry`: reloads S, handles E2 again, saves with `expectedVersion = 2` and marks E2. | stored: version 3, `received = ["PaymentCaptured", "StockReserved"]`; E2 marked |

The race is between steps 4 and 6: B's load comes before A's save, and B's save after it.

## Result the fix must give

- S has version 3 and `state.received` holds both events (in either order; here E1 first).
- E1 and E2 are both marked for `(ParallelSaga, S)`.
- The save at step 6 throws `OPTIMISTIC_CONCURRENCY` with `sagaType = ParallelSaga`, `sagaId = S`, `expectedVersion = 1` and `actualVersion = 2` in its context (§9.1). B's retry catches it, so the test sees it through a wrapper on the saga store.
- Both runs end without an error, and both events are acked.

## Without the fix

With a last-writer-wins upsert, step 6 succeeds and stores `received = ["StockReserved"]`, version 2. E1 is marked and acked, so it is never delivered again, and the saga never has it.

## Also from the model

- A run that crashes between any two steps loses only what it held in memory: its event, unmarked, is delivered again and handled on the saga as then stored. Crash B after step 4 and redeliver E2 to a new run: the result is the same as above, through a fresh load instead of a retry.
