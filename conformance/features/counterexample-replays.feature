Feature: Counterexample replays
  Each scenario replays a counterexample: a TLA-ID model's trace (tla-id/,
  Findings in tla-id/README.md) or one found in review, with its actors,
  its steps in a fixed order, a crash or a late commit, and the result the
  fix must give. They cover the saga store and handler (§9.1, §13.3, §13.5),
  repeats (§14.1), catch-up (§18.1), nesting (§11.1) and timeouts (§19.1).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- P1 · Lost saga update -------------------------------------------------

  @replay.p1-two-events-one-saga
  Scenario: Two runs that handle different events on one saga both keep their change
    Given a saga type "ParallelSaga" whose step "collect" is reported by both PaymentCaptured and StockReserved
    And each of its continueWhen handlers appends its event's name to state.received and returns no commands
    And a saga "ParallelSaga" / "S" that is RUNNING at version 1 with state.received = []
    And two SagaEventHandler runs A and B outside any unit of work
    When run A receives PaymentCaptured "E1", finds it unmarked and loads "S" at version 1
    And run B receives StockReserved "E2", finds it unmarked and loads "S" at version 1
    And run A handles "E1" and saves "S" with expectedVersion = 1 and marks "E1", in one write
    And run B handles "E2" and saves "S" with expectedVersion = 1
    Then run B's save throws OPTIMISTIC_CONCURRENCY with sagaType "ParallelSaga", sagaId "S", expectedVersion 1 and actualVersion 2
    And run B's save writes nothing
    When run B's withRetry reloads "S", handles "E2" again and saves with expectedVersion = 2 and marks "E2"
    Then "S" has version 3 and state.received holds both "PaymentCaptured" and "StockReserved"
    And "E1" and "E2" are both marked for ("ParallelSaga", "S")
    And both runs end without an error, and both events are acked

  # --- P2 · A saga step runs twice -------------------------------------------

  @replay.p2-crash-after-dispatch
  Scenario: A saga step whose run crashes after its dispatch runs once
    Given a saga "TransferSaga" / "S" that is RUNNING at version 1
    And its continueWhen handler for PaymentCaptured returns ReserveStock at index 0 and NotifyCustomer at index 1
    And a PaymentCaptured event "E" with correlationId "S"
    When run 1 receives "E", finds it unmarked and loads "S" at version 1
    And run 1 handles "E" and dispatches ReserveStock and NotifyCustomer, which are processed
    And run 1 crashes before it saves "S"
    And "E", unmarked and unacked, is delivered again to run 2, which loads "S" at version 1
    And run 2 handles "E" and dispatches ReserveStock and NotifyCustomer again
    Then each of run 2's commands has the ID run 1's had, derived from "TransferSaga/<E.id>/<index>" and E.occurredAt
    And each of run 2's dispatches answers status "duplicate" with the events of run 1's dispatch
    And processed_commands has one row per command, and each target aggregate has exactly one event from it
    When run 2 saves "S" with expectedVersion = 1 and marks "E", in one write, and acks "E"
    Then "S" has version 2 and "E" is marked

  # --- P3 · The repeat mark in eventual mode ---------------------------------

  @replay.p3-crash-between-append-and-mark
  Scenario Outline: An eventual command retried around a crash changes state once
    Given an account stream at version v and no mark for command ID "K"
    And the EventualConsistencyPipeline on a real database, with an event bus the test can watch
    When the client sends Deposit with command ID "K"
    And <what happens to the first run>
    And the client, with no answer, sends Deposit with command ID "K" again
    Then run 2 answers status "<run 2's answer>"
    And the stream has exactly one MoneyDeposited from "K", at version v + 1
    And processed_commands has one row for "K"
    And every answer for "K" holds the same commandId and events
    And the bus published only events that committed

    Examples:
      | what happens to the first run                                                               | run 2's answer |
      | run 1 commits its events and the mark for "K" in one write, then crashes before the enqueue | duplicate      |
      | run 1 crashes before it commits, so nothing is stored and "K" is not marked                 | processed      |
      | run 1 and run 2 both pass the check, and run 1 commits first                                | duplicate      |

  # --- P4 · An event stranded behind the cursor ------------------------------

  @replay.p4-commit-out-of-id-order
  Scenario: Catch-up delivers an event that commits after a higher ID
    Given an empty event store and a subscription on $all with lastSeen = null
    And a CronDispatcher whose handler records the events it gets
    When command Slow raises its event with ID "I1"
    And command Fast raises its event with ID "I2", so "I1" < "I2"
    And Fast's append commits, at position 1
    And the CronDispatcher runs one pass
    Then the handler has got Fast's event, and lastSeen is "I2"
    When Slow's append commits, at position 2
    And the CronDispatcher runs one pass
    Then the handler has got Slow's event, after Fast's: position order, not ID order
    And lastSeen is "I1"
    And a third pass delivers nothing, and isCaughtUp is true

  # --- P5 · A repeated command gets no useful answer -------------------------

  @replay.p5-retry-after-lost-answer
  Scenario: A client that lost its answer gets the first run's answer on a retry
    Given an account "alice"
    When the client sends a deposit to "alice" with x-command-id "K"
    And the command is processed, but the client never gets the answer
    And the client sends the same request again with x-command-id "K"
    Then the answer is 200 with status "duplicate"
    And it has the commandId and events of the first run: each event's eventId, eventType, streamId and version
    And the deposit changed the balance of "alice" once
    And the repeat is never an error answer

  # --- P7 · Compensation is lost ---------------------------------------------

  @replay.p7-compensate-loaded-saga
  Scenario: A saga loaded from the store compensates the steps it saved
    Given a saga type "TransferSaga" with steps "withdraw" and "deposit", each with a compensation factory
    And a saga "S" that has finished both steps and is saved RUNNING with compensations ["withdraw", "deposit"]
    And the worker restarts, so no run holds "S" in memory
    When a failure event for "S" reaches a new run, which loads "S" from the store
    Then the run pops "deposit", dispatches its compensating commands and saves "S" with compensations ["withdraw"]
    And then pops "withdraw", dispatches its compensating commands and saves "S" FAILED with compensations []
    And only that last save carries the failure event's mark
    And both steps are compensated, newest first

  # --- P8 · A resumed compensation skips a step ------------------------------

  @replay.p8-resumed-compensation
  Scenario: A resumed compensation's commands don't collide with the first entry's
    Given a saga "TransferSaga" / "S" that is RUNNING with compensations ["withdraw", "deposit"]
    When a run handles a failure event for "S", pops "deposit", dispatches its compensating commands and saves "S" with compensations ["withdraw"]
    And the run crashes before it pops the next entry
    And the failure event is delivered again to a new run, which loads "S" COMPENSATING with compensations ["withdraw"]
    And the new run pops "withdraw" and dispatches its compensating commands
    Then the ID of each "withdraw" command is derived from "TransferSaga/S/compensate/1/withdraw/<index>" and the saga's startedAt
    And the ID of each "deposit" command was derived from "TransferSaga/S/compensate/2/deposit/<index>"
    And so the "withdraw" commands are processed, not answered as duplicates of the "deposit" commands
    And "S" ends FAILED with compensations [], with both steps compensated

  # --- P9 · A failure overtakes the save of the step before it ---------------

  @replay.p9-failure-overtakes-save
  Scenario: A failure that arrives before the step before it is saved is early and retried
    Given a saga type with steps "reserveStock", "capturePayment" and "ship"
    And a saga "S" that is RUNNING with currentStep "reserveStock" and compensations ["reserveStock"]
    When run A handles the event reporting capturePayment's success and dispatches ship's command
    And ship fails, and its failure event reaches run B before run A saves "S"
    Then run B loads "S" with currentStep "reserveStock" and throws SAGA_EVENT_EARLY with eventStep "ship" and currentStep "reserveStock"
    And run B writes nothing and does not mark the failure event, which stays unacked
    When run A saves "S" with currentStep "capturePayment" and compensations ["reserveStock", "capturePayment"]
    And the failure event is delivered again
    Then it is handled, and both "capturePayment" and "reserveStock" are compensated, newest first
    And "S" ends FAILED

  # --- P10 · A saga applies an event twice -----------------------------------

  @replay.p10-crash-between-save-and-mark
  Scenario Outline: A crash or a second delivery around a saga's save compensates each step at most once
    Given a saga "S" that is COMPENSATING with compensations ["reserveStock"]
    And a failure event "F" for "S" that run A is handling
    When run A pops "reserveStock" and dispatches its compensating commands
    And run A's save of "S", FAILED with compensations [], and the mark of "F" are one write
    And <what happens>
    Then <what the next delivery finds>
    And the compensating commands of "reserveStock" are processed once
    And "S" ends FAILED, saved once with "F" marked

    Examples:
      | what happens                                            | what the next delivery finds                                                                  |
      | run A crashes before that write commits                 | "S" as it was and "F" unmarked: it pops "reserveStock" again, and its commands are duplicates |
      | run A crashes after that write commits, before it acks  | "F" marked: it acks "F" as a repeat, without handling it again                                |
      | "F" is delivered a second time after that write commits | "F" marked: it acks "F" as a repeat, without handling it again                                |

  # --- P11 · A timeout fails a saga that has completed -----------------------

  @replay.p11-timeout-after-complete
  Scenario Outline: A saga that completes between the timeout query and its handling stays COMPLETED
    Given a saga "S" that is RUNNING at version 3, and whose type <has handler> compensateWhenSagaTimeout
    When the SagaTimeoutScheduler's loadTimedOut finds "S" at version 3
    And a run handles the completedWhen event of "S" and saves it COMPLETED at version 4
    And the scheduler handles "S"
    Then <what the scheduler meets>
    And "S" stays COMPLETED at version 4
    And no dead letter is written

    Examples:
      | has handler | what the scheduler meets                                                                                      |
      | has         | the saga handler finds "S" ended and returns without writing, and the scheduler neither gives up nor fails "S"  |
      | has no      | sagaStore.fail("S", "timeout", 3) conflicts, and the scheduler drops "S"                                      |

  # --- P12 · A saga is compensated and completes -----------------------------

  @replay.p12-late-event-during-claim
  Scenario Outline: A late last event racing the timeout's claim never leaves a saga both compensated and COMPLETED
    Given a saga "S" that is RUNNING at version 3 with a step on its stack, and whose type has compensateWhenSagaTimeout
    And the SagaTimeoutScheduler's query has read "S" at version 3
    And a run has loaded "S" at version 3 to handle its late completedWhen event
    When <who writes first> saves "S" first, with expectedVersion = 3
    Then <what the other write meets>
    And <how the saga ends>
    And "S" is never both compensated and COMPLETED

    Examples:
      | who writes first     | what the other write meets                                                                                              | how the saga ends                                                               |
      | the claim            | the late event's save conflicts, and on its reload it finds "S" COMPENSATING and is held: it dispatches nothing forward | "S" is compensated and ends FAILED, with no command dispatched before the claim |
      | the late event's run | the claim conflicts, and the scheduler drops "S" without a retry                                                        | "S" stays COMPLETED, and no compensating command is dispatched                  |

  # --- P13 · A late event restarts a timed-out saga --------------------------

  @replay.p13-late-event-while-compensating
  Scenario: A late continueWhen event on a COMPENSATING saga is held and compensated
    Given a saga type with steps "reserveStock", "capturePayment" and "ship"
    And a saga "S" that the timeout has claimed: COMPENSATING with compensations ["reserveStock"]
    And capturePayment's command was sent before the claim and finishes later
    When its continueWhen event reaches "S"
    Then the handler runs and registers the compensation of "capturePayment", which is now on top of the stack
    And none of the commands it returns are dispatched, so ship's command is never sent
    And the handler goes on to compensate, popping "capturePayment" first and then "reserveStock"
    And "S" never goes back to RUNNING, and ends FAILED

  # --- P14 · A step that finishes after the saga failed ----------------------

  @replay.p14-late-event-after-failed
  Scenario: A step that finishes after the timeout failed the saga is undone
    Given a saga type "TransferSaga" with a compensation factory for step "capturePayment"
    And a saga "S" that the timeout has failed: FAILED, with nothing left to compensate
    And capturePayment's command was sent before and finishes later
    When its continueWhen event reaches "S"
    Then the handler runs only to learn the compensation it registers
    And it dispatches the commands of that entry's factory and nothing else
    And their IDs are derived from "TransferSaga/S/late/capturePayment/<index>" and the saga's startedAt
    And "S" stays FAILED, unchanged
    And the event is not rejected with SagaAlreadyCompletedError: it is marked processed and acked

  # --- P15 · A failed attempt leaves a saga's command committed --------------

  @replay.p15-nested-command-rolled-back
  Scenario: A nested command leaves nothing when the outer attempt rolls back
    Given a strong command "C1" whose event runs a saga, from C1's publishAll, that dispatches the strong command "C2"
    When "C1" begins its unit of work and its event's saga dispatches "C2"
    Then "C2" joins C1's unit of work: its pipeline begins, commits and rolls back nothing of its own
    When C1's attempt fails after "C2" has run, and "C1" rolls its unit of work back
    Then the store has none of C2's events
    And processed_commands has no mark for "C2"
    And nothing that C2's publishAll wrote is stored

  # --- P16 · A nested conflict drops the outer command's events --------------

  @replay.p16-nested-conflict
  Scenario: A conflict in a nested command reruns the whole attempt
    Given a strong command "C1" whose saga dispatches the strong command "C2", nested in C1's unit of work
    And another writer appends to C2's stream after "C2" loads it
    When C2's append throws OPTIMISTIC_CONCURRENCY
    Then C2's withRetry runs it once and rethrows the conflict unchanged
    And C1's withRetry, which began the unit of work, rolls the whole attempt back
    And runs it again from the idempotency check
    And the rerun commits C1's events and C2's events together
    And no commit has C1's events without C2's

  # --- P17 · A saga step runs zero times -------------------------------------

  @replay.p17-nested-mark-rolled-back
  Scenario: A nested command whose attempt rolls back runs once on the rerun
    Given a strong command "C1" whose saga dispatches the strong command "C2", nested in C1's unit of work
    When "C2" runs and its mark is collected by C1's unit of work
    And C1's attempt rolls back after "C2" ran
    Then processed_commands has no mark for "C2"
    When C1's withRetry runs the attempt again
    Then the saga dispatches "C2" again under the same derived ID
    And the idempotency check finds no mark, and "C2" runs
    And after the commit C2's events are stored once, with one mark for "C2"

  # --- P18 · A strong-mode saga never reaches its next step ------------------

  @replay.p18-strong-saga-next-step
  Scenario: A two-step saga run nested in a strong command completes with it
    Given a saga type started by C1's event, whose first step's command "C2" and second step's command "C3" are strong
    When "C1" runs, and its publishAll runs the saga handler inside C1's unit of work
    Then the handler saves the new saga and marks C1's event before it dispatches "C2"
    When "C2" runs nested and its event reaches the saga handler
    Then the handler loads the saga as the unit of work has saved it, so the event is neither skipped nor early
    And it saves the saga before it dispatches "C3"
    When "C3" runs nested and its completedWhen event reaches the saga handler
    Then the handler loads the saga at its last save in the unit and saves it COMPLETED
    And "C1" commits, with every event, mark and save of C2, C3 and the saga
    And the saga is COMPLETED

  # --- P19 · An early saga event is retried forever --------------------------

  @replay.p19-early-event-never-unblocked
  Scenario Outline: An early event whose step before it is never saved is dead-lettered and replayed as a late step
    Given a saga type with steps "reserveStock" and "capturePayment" and an earlyEventWindow
    And a saga "S" that is RUNNING with currentStep null, because reserveStock's event was lost
    And capturePayment's success event "E" for "S"
    When the CronDispatcher's handler gets "E"
    Then the handler throws SAGA_EVENT_EARLY, and catch-up stops at "E" and tries again next run
    When a run handles "E" once now - E.occurredAt has reached the earlyEventWindow
    Then the handler dead-letters "E" with code SAGA_EVENT_EARLY, writes nothing else and returns
    And catch-up moves its cursor past "E", which stays unmarked
    When the SagaTimeoutScheduler times "S" out, leaving it <status>
    And an operator replays the dead letter of "E"
    Then "E" is handled as a late step: <late step>
    And the dead letter is deleted

    Examples:
      | status       | late step                                      |
      | COMPENSATING | held, its step registered and then compensated |
      | FAILED       | undone, its step's compensation dispatched     |

  # --- P20 · A compensation is lost or retried forever -----------------------

  @replay.p20-stuck-compensation
  Scenario: A compensation that keeps failing is given up on once, with its steps in a dead letter
    Given a saga "S" that is COMPENSATING at version 5 with compensations ["reserveStock", "capturePayment"]
    And the compensating commands of "capturePayment" fail with a retryable error on every dispatch
    When the SagaTimeoutScheduler finds "S" timed out, inside its compensationWindow
    Then it resumes "S" with a SagaTimeout whose sagaVersion is 5, saving no claim
    And the handler pops "capturePayment", its dispatch fails, and nothing is saved
    And "S" keeps version 5 and its updatedAt, so its compensationWindow keeps running
    When the scheduler runs again, each time inside the window
    Then each run resumes "S" the same way, and no resume saves "S" without popping an entry
    When the scheduler runs once now - updatedAt has reached the compensationWindow
    Then it reloads "S" and fails it with reason "compensation-stuck" and expectedVersion 5
    And "S" keeps compensations ["reserveStock", "capturePayment"]
    And a SAGA_COMPENSATION_STUCK dead letter naming "reserveStock" and "capturePayment" is written in the same unit of work
    And later runs don't find "S", so it is FAILED once
    And every finished step is either compensated or named in that dead letter
