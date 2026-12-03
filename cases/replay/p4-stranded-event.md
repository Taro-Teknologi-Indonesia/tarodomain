# P4 · An event stranded behind the cursor

| | |
|---|---|
| Case | `replay.p4-commit-out-of-id-order` |
| Model | [`tla-id/Cursor.tlaid`](../../tla-id/Cursor.tlaid), counterexample from `Cursor_bug.cfgid` |
| Property | `EveryCommittedEventDelivered`: every committed event is eventually delivered (liveness) |
| Spec | §3.1 positions, §18.1, §18.3, §24.3, §24.4.1 |

An event takes its UUIDv7 ID when it is raised, and its append commits later. Two commands can take IDs in one order and commit in the other. Without the fix catch-up reads `event_id > lastSeen`: once the cursor has passed the later ID, the event that committed after it has a lower ID and is never read.

## Actors

- **Slow** and **Fast**: two commands, each appending one event to its own stream, so optimistic concurrency never orders them.
- **Cron**: the CronDispatcher (§18.3) with one subscription on `$all` and a handler that records the events it gets. It is the only delivery path here: the queue enqueue failed, the case cron is for (§11.2).

## Setup

An empty event store and the subscription, `lastSeen = null`.

## Steps

| # | Actor | Does | Afterwards |
|---|---|---|---|
| 1 | Slow | Raises its event: ID **I1**. | |
| 2 | Fast | Raises its event: ID **I2**, so I1 < I2. | |
| 3 | Fast | Its append commits. | Fast's event has position 1 |
| 4 | Cron | One pass: loads the events after the cursor, delivers them, moves the cursor. | delivered: Fast's event; `lastSeen = I2` |
| 5 | Slow | Its append commits. | Slow's event has position 2 |
| 6 | Cron | One pass. | delivered: Slow's event; `lastSeen = I1` |

On a store with a Sequencer (§24.4.1), "commits" in steps 3 and 5 is the append's commit followed by a Sequencer run, which gives the position.

## Result the fix must give

- The handler got both events, Fast's then Slow's: position order, not ID order.
- After step 6 the subscription's `lastSeen` is I1, the last event delivered, though it is the lower ID.
- A third pass delivers nothing (`isCaughtUp`).

## Without the fix

Step 6 reads `event_id > I2`. I1 < I2, so Slow's event is never returned, by this pass or any later one.

## Driving it

Give the two events their IDs before either append: make I1 and I2 as two UUIDv7s in that order, and construct Slow's event with I1 and Fast's with I2. Then run the steps one after another in the test: no threads are needed, because the trace only needs the commits in the order 3, 5 and the cron passes between them.

**Sequencer variant** (PostgreSQL, SQLite: the case's real risk there). Open two transactions. Slow inserts first, so its row has the lower `seq`; Fast inserts second. Commit Fast, run the Sequencer, run a cron pass (Fast delivered). Then commit Slow, run the Sequencer, run a cron pass. Slow must be delivered, with position 2: the Sequencer gives positions to committed rows only, so Slow's lower `seq` doesn't put it before Fast.
