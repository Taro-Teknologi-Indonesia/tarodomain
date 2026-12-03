# P3 · The repeat mark in eventual mode

| | |
|---|---|
| Case | `replay.p3-crash-between-append-and-mark` |
| Model | [`tla-id/RepeatMark.tlaid`](../../tla-id/RepeatMark.tlaid), counterexample from `RepeatMark_bug.cfgid` |
| Invariant | `EachCommandAppliedAtMostOnce`, and `PublishedOnlyCommitted` |
| Spec | §11.2 steps 6–8, §14.1, §4.2 |

A client sends a command with an `x-command-id`, gets no answer, and sends it again with the same ID. Without the fix the eventual pipeline appends the events, publishes them and writes the mark as three separate steps, and a run that dies after the append leaves events with no mark: the retry passes the check and appends again.

## Actors

- **The client**, which sends `Deposit` with command ID **K**, and sends it again, with K, when it gets no answer.
- **Runs** of the `EventualConsistencyPipeline` (§11.2) on a real database, with an event bus the test can watch.

## Setup

An account stream at version 0 or later, call it version v. No mark for K.

## Steps: a crash after the commit

| # | Actor | Does | Afterwards |
|---|---|---|---|
| 1 | client | Sends `Deposit`, ID K. | |
| 2 | Run 1 | Check: K not marked. Handles it: one `MoneyDeposited` at version v + 1, collected with the mark for K. | nothing committed yet |
| 3 | Run 1 | Step 7: commits the events and the mark in one write. | stream at v + 1; K marked, with its result |
| 4 | Run 1 | **Crashes** before step 8, the enqueue, and before it answers. | nothing published |
| 5 | client | No answer: sends `Deposit` again, ID K. | |
| 6 | Run 2 | Check: K is marked. Reads the stored result. | |
| 7 | Run 2 | Answers `status: duplicate` with the result of step 3. | stream still at v + 1 |

## Steps: a crash before the commit

As above, but Run 1 crashes between steps 2 and 3. The unit of work never commits, so nothing is in the store and K isn't marked. Run 2's check passes, it runs the command and commits once, and answers `processed`.

## Steps: two runs race

Both sends arrive while neither run has committed. Run 1 and Run 2 both pass the check, both collect an event at v + 1 and the mark for K. Run 1 commits. Run 2's commit fails: the mark's key, or the stream version, rejects it, and it writes nothing. Run 2 treats it as a repeat and answers `duplicate` with Run 1's result (§11.2). (If Run 2 lost on the stream version first, its retry re-checks, finds K marked, and answers the same way.)

## Result the fix must give

In every variant:

- The stream has exactly one `MoneyDeposited` from K, and `processed_commands` one row for K.
- Every answer for K holds the same `commandId` and `events` (§4.2, P5): `processed` the first time it is answered, `duplicate` after.
- The bus published only events that committed: nothing from a run that crashed before its commit or lost the race. After the crash after the commit, the event is in the store but not published; the CronDispatcher delivers it from its subscription (§11.2, §18.3), which the test can show with one catch-up pass.

## Without the fix

With the append, the publish and the mark as separate writes, Run 1 crashes after the append and before the mark. Run 2's check finds no mark, runs the command again, and appends a second `MoneyDeposited`: K applied twice.

## Driving it

A crash after the commit is a test hook that throws after `UnitOfWork.commit()` returns and before the bus enqueues; the test then dispatches the same command again. A crash before the commit is the same hook before `commit()`. The race needs both runs held after their check until both have passed it: a hook on the check that waits on a latch.
