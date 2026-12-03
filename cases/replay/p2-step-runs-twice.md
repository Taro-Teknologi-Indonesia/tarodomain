# P2 · A saga step runs twice

| | |
|---|---|
| Case | `replay.p2-crash-after-dispatch` |
| Model | [`tla-id/SagaStep.tlaid`](../../tla-id/SagaStep.tlaid), counterexample from `SagaStep_bug.cfgid` |
| Invariant | `EachStepRunsAtMostOnce`: each command a saga step sends takes effect at most once |
| Spec | §2.2 derived IDs, §13.1 step 6, §13.3 step 6 before step 7, §14.1 |

Outside a unit of work the saga handler dispatches its commands before it saves (§13.3 step 6, then 7). A run that dies between the two leaves its event unacked, the queue delivers it again, and the handler dispatches the same commands again. Without the fix each dispatch has a fresh UUIDv7, so the command pipeline can't tell the resent commands from new ones, and the step runs twice.

## Actors

- **Run 1** and **Run 2**: two `SagaEventHandler` runs outside any unit of work (queue consumers, §10.5), one after the other.
- **The saga type** `TransferSaga`: `PaymentCaptured` continues it, on a step in `stepOf` that isn't early, and its handler returns two commands, `ReserveStock` (index 0) and `NotifyCustomer` (index 1).
- **The command pipeline**, with its `processed_commands` store, and the aggregates the two commands change.

## Setup

One saga, `TransferSaga` / `S`: `RUNNING`, version 1. One event **E**, `PaymentCaptured`, with `correlationId = S`.

## Steps

| # | Actor | Does | Afterwards |
|---|---|---|---|
| 1 | Run 1 | Receives E, not marked; loads S (version 1). | |
| 2 | Run 1 | Handles E; step 6: dispatches `ReserveStock` and `NotifyCustomer`. | both commands processed: two `processed_commands` rows, each aggregate one new event |
| 3 | Run 1 | **Crashes** before step 7. | S still version 1; E not marked, not acked |
| 4 | Run 2 | Receives E again (redelivery), not marked; loads S (version 1). | |
| 5 | Run 2 | Handles E; step 6: dispatches `ReserveStock` and `NotifyCustomer` again. | each dispatch answers `status: duplicate` |
| 6 | Run 2 | Step 7: saves S with `expectedVersion = 1` and marks E, in one write; acks E. | S version 2; E marked |

## Result the fix must give

- Step 5's commands have the IDs step 2's had: each is the §2.2 derivation from `"TransferSaga/<E.id>/<index>"` and `E.occurredAt`, whatever ID the handler set.
- Each command ran once: `processed_commands` has two rows, one per command, and each target aggregate has exactly one event from it.
- Both dispatches in step 5 answer `duplicate`, with the events of step 2's runs (§4.2, P5).
- S has version 2 and E is marked.

## Without the fix

With a fresh UUIDv7 per dispatch, step 5's commands have new IDs, the pipeline runs them, and each aggregate has two events: the step ran twice.

## Also from the model

- **A save conflict** has the same effect as a crash: another run saves S between Run 1's load and its save, Run 1's save conflicts, and §13.3's retry reloads S and dispatches again. The derived IDs make those commands duplicates too. Test it by saving S from outside between steps 2 and 3 instead of crashing: Run 1's retry must end with S saved once more and each command run once.
