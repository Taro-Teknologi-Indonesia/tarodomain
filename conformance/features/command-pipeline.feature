Feature: Command pipeline
  A command runs in a pipeline (§11): an idempotency check, a unit of work
  (§11.4) around the handler and the processed_commands mark (§14.1), and
  ConcurrencyChecker.withRetry around it all (§11.5, §16.2). In strong mode
  the unit of work holds every write of the attempt (§11.1, §15.1); in
  eventual mode it holds the append and the mark, and the bus publishes
  after the commit (§11.2). A nested command joins the active unit of work.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Strong mode -----------------------------------------------------------

  @pipeline.strong-all-or-nothing
  Scenario Outline: A failing handler in strong mode rolls the whole attempt back
    Given a command routed to the StrongConsistencyPipeline
    And a <handler> on the InMemoryEventBus that throws for the command's event
    When the command is dispatched
    Then the UnitOfWork is rolled back
    And none of the command's events are in the event store
    And no other write of the attempt is left, its processed_commands mark included

    Examples:
      | handler    |
      | projection |
      | saga       |

  # --- Eventual mode ---------------------------------------------------------

  @pipeline.eventual-one-write
  Scenario Outline: The events and the mark commit in one write
    Given a command routed to the EventualConsistencyPipeline
    And the unit of work's write fails at <the failing part>
    When the command is dispatched
    Then neither the command's events nor its processed_commands mark are stored
    And a retry with the same command ID passes the idempotency check and appends the events once

    Examples:
      | the failing part                         |
      | the append of the events                 |
      | the insert of the processed_commands row |

  @pipeline.eventual-publish-after-commit
  Scenario Outline: The eventual bus publishes only committed events
    Given a command routed to the EventualConsistencyPipeline
    And the QueueEventBus holds the events published while the unit of work is active
    When <what happens to the attempt>
    Then <what the bus sends>

    Examples:
      | what happens to the attempt                  | what the bus sends                                  |
      | the handler publishes, before the commit     | nothing is enqueued yet                             |
      | the attempt commits                          | the held events are enqueued, after the commit      |
      | the attempt rolls back                       | the held events are dropped and nothing is enqueued |
      | the attempt's mark loses the race on its key | the held events are dropped and nothing is enqueued |

  @pipeline.eventual-handlers-outside-unit
  Scenario: In eventual mode projections and sagas run later, in the queue consumer
    Given a command routed to the EventualConsistencyPipeline
    And a projection and a saga on the queue consumer's InMemoryEventBus
    And the projection throws for the command's event
    When the command is dispatched
    Then its unit of work holds only the append of the events and the processed_commands mark
    And no projection or saga runs while the command is dispatched
    And the events and the mark are committed
    And when the queue consumer handles the event later, the projection throws
    But the command's events and mark stay stored

  @pipeline.eventual-lost-enqueue-caught-up
  Scenario Outline: Events whose enqueue was lost are caught up by the CronDispatcher
    Given a command routed to the EventualConsistencyPipeline, whose unit of work commits
    And <what goes wrong>, so none of its events is enqueued
    And a subscription whose cursor is before the command's events
    When the CronDispatcher runs
    Then it reads the command's events from the store and hands each to the subscription's handler
    And the subscription's cursor advances past them

    Examples:
      | what goes wrong                                      |
      | the enqueue after the commit fails                   |
      | the run dies after the commit and before the enqueue |

  @pipeline.eventual-enqueue-failure-logged
  Scenario: A failed enqueue after the commit is logged, and the dispatch answers processed
    Given a command routed to the EventualConsistencyPipeline, whose unit of work commits
    And the enqueue of the held events after the commit fails
    When the command is dispatched
    Then the failed enqueue is logged, not thrown
    And the CommandDispatchResult has status "processed" with the committed events
    And the command's events and its processed_commands mark stay in the store

  # --- Choosing the pipeline (§11.3, §15.3) ----------------------------------

  @pipeline.per-command-override
  Scenario Outline: A command's override, or else the default, picks its pipeline
    Given the app's default consistency is <default>
    And OpenAccount is registered with <option>
    When an OpenAccount command is dispatched
    Then Framework.dispatch routes it to the <pipeline>

    Examples:
      | default  | option                      | pipeline                    |
      | eventual | { consistency: 'strong' }   | StrongConsistencyPipeline   |
      | strong   | { consistency: 'eventual' } | EventualConsistencyPipeline |
      | eventual | no consistency option       | EventualConsistencyPipeline |
      | strong   | no consistency option       | StrongConsistencyPipeline   |

  # --- Execution context (§5.5) ----------------------------------------------

  @pipeline.context-restored
  Scenario Outline: The pipeline brings the enclosing ExecutionContext back after the handler, whether it returned or threw
    Given a command with correlationId C and causationId K, routed to the <pipeline>, whose handler <ends>
    And no ExecutionContext is set
    When the command is dispatched
    Then its handler sees an ExecutionContext with correlationId C, causationId the command's id and commandCausationId K
    And the enclosing context, none, is back after the handler <ended>
    And after dispatch ends no correlationId, causationId or commandCausationId is set
    When ExecutionContext.run is called with a context C2 while the context C1 is set, and its work throws
    Then the context C1 is set again after run

    Examples:
      | pipeline                    | ends                         | ended   |
      | StrongConsistencyPipeline   | returns                      | returns |
      | EventualConsistencyPipeline | returns                      | returns |
      | StrongConsistencyPipeline   | throws a non-retryable error | throws  |
      | EventualConsistencyPipeline | throws a non-retryable error | throws  |

  @pipeline.nested-context-restored
  Scenario Outline: A nested command leaves the outer command's ExecutionContext intact
    Given a strong command O with correlationId C and causationId K
    And O's saga dispatches a nested command N from inside publishAll, routed to the <pipeline>, whose handler <ends>
    When O is dispatched
    Then N's handler sees an ExecutionContext with N's correlationId, causationId N's id and commandCausationId N's causationId
    And right after N's dispatch <ended>, the code that dispatched N sees O's ExecutionContext again: correlationId C, causationId O's id and commandCausationId K
    And it does not see N's context, nor an empty one

    Examples:
      | pipeline                    | ends                         | ended    |
      | StrongConsistencyPipeline   | returns                      | returned |
      | EventualConsistencyPipeline | returns                      | returned |
      | StrongConsistencyPipeline   | throws a non-retryable error | threw    |
      | EventualConsistencyPipeline | throws a non-retryable error | threw    |

  @pipeline.context-async-local
  Scenario: With async-local storage installed, concurrent requests never see each other's context
    Given the Kernel's context storage is async-local storage, such as Node's AsyncLocalStorage
    And two commands A and B with different correlationIds, whose handlers each wait before raising an event
    When A and B are dispatched at the same time, so their handlers overlap
    Then A's handler sees only A's ExecutionContext and B's handler only B's, before and after the wait
    And A's events carry A's correlationId and B's events B's

  # --- Repeats (§14.1) -------------------------------------------------------

  @pipeline.mark-race-is-duplicate
  Scenario Outline: Two runs of one command that both pass the check commit once
    Given a command routed to the <pipeline>
    And two runs of the command that both pass the idempotency check, appending to different streams
    When both runs reach the commit
    Then one run commits its events and its processed_commands mark
    And the other run's mark is rejected by the primary key of processed_commands
    And that run's whole unit of work rolls back: <rolled back>
    And it is not retried
    And it answers status "duplicate" with the first run's commandId and events

    Examples:
      | pipeline                    | rolled back                                                   |
      | EventualConsistencyPipeline | it appends nothing                                            |
      | StrongConsistencyPipeline   | its events, projection writes, saga saves and nested commands |

  @pipeline.repeat-answers-duplicate
  Scenario: Dispatching a processed command ID again answers duplicate
    Given a command that has been dispatched and processed
    When a command with the same ID is dispatched again
    Then the handler does not run
    And the CommandDispatchResult has status "duplicate"
    And its commandId and events are the first run's, read with getResult(commandId)

  @pipeline.strong-retry-finds-mark
  Scenario: A strong command that conflicts finds, on its retry, the mark another run wrote
    Given two strong runs of one command, with the same command ID, that both pass the idempotency check
    And the first run commits its events and its processed_commands mark
    And the second run's save throws OptimisticConcurrencyError at the stream's version
    When the second run's withRetry runs the attempt again
    Then the idempotency check in step 2.1 finds the first run's mark
    And the handler does not run again and nothing is appended
    And the second run answers status "duplicate" with the first run's commandId and events

  @pipeline.already-processed-is-duplicate
  Scenario: COMMAND_ALREADY_PROCESSED inside the pipeline becomes a duplicate result
    Given a command whose processed_commands insert hits the key in the adapter, which throws an error with code COMMAND_ALREADY_PROCESSED
    When the command is dispatched
    Then the attempt's unit of work rolls back and the error is not retried
    And the dispatch answers status "duplicate" with the result getResult(commandId) returns
    And no error with code COMMAND_ALREADY_PROCESSED reaches the caller

  # --- Retry (§16.2) ---------------------------------------------------------

  @pipeline.retry-on-conflict
  Scenario: A conflict reruns the command against the reloaded aggregate
    Given a command whose save throws OptimisticConcurrencyError because another run saved the aggregate
    When the command is dispatched
    Then withRetry runs the command again
    And each rerun reloads the aggregate at its latest version, executes the command and saves again
    And it retries at most 3 times by default, with a 10ms, 20ms and 40ms backoff

  @pipeline.no-retry-on-domain-error
  Scenario Outline: A domain or configuration error is not retried
    Given a command whose handling throws a <category> error
    When the command is dispatched
    Then the handler runs once
    And the error goes up to the caller without a retry

    Examples:
      | category      |
      | domain        |
      | configuration |

  @pipeline.retry-exhausted-rethrows
  Scenario: The conflict goes up after the last retry
    Given a command whose save throws OptimisticConcurrencyError on every attempt
    And the ConcurrencyChecker has its default of 3 retries
    When the command is dispatched
    Then the command runs 4 times: the first attempt and 3 retries
    And after the last retry the OptimisticConcurrencyError goes up to the caller
    And none of the command's events and no processed_commands mark are stored

  @pipeline.concurrency-checker
  Scenario Outline: ConcurrencyChecker asserts versions and retries only OptimisticConcurrencyError
    Given a ConcurrencyChecker with its defaults
    When <call>
    Then <outcome>

    Examples:
      | call                                                                                     | outcome                                                                  |
      | assert(3, 3, "BankAccount-acc-001") is called                                            | it returns without an error                                              |
      | assert(3, 4, "BankAccount-acc-001") is called                                            | it throws OptimisticConcurrencyError                                     |
      | withRetry runs an operation that throws OptimisticConcurrencyError once, then returns 42 | it runs the operation twice and returns 42                               |
      | withRetry runs an operation that throws a domain error                                   | it runs the operation once and rethrows the domain error without a retry |

  @pipeline.concurrency-defaults
  Scenario Outline: ConcurrencyChecker's defaults are maxRetries 3, initialMs 10, multiplier 2 and maxMs 1000
    Given a ConcurrencyChecker created with no options
    When computeDelay(<attempt>) is called
    Then it returns between <low> and <high> milliseconds, that is <without jitter> ±10%
    And its maxRetries is 3

    Examples:
      | attempt | without jitter | low | high |
      | 0       | 10             | 9   | 11   |
      | 1       | 20             | 18  | 22   |
      | 2       | 40             | 36  | 44   |
      | 7       | 1000, not 1280 | 900 | 1100 |

  @pipeline.compute-delay
  Scenario Outline: computeDelay backs off exponentially, up to maxMs, with ±10% jitter
    Given a ConcurrencyChecker with initialMs 10, multiplier 2 and maxMs 30
    When computeDelay(<attempt>) is called
    Then it returns between <low> and <high> milliseconds, that is <without jitter> ±10%

    Examples:
      | attempt | without jitter | low | high |
      | 0       | 10             | 9   | 11   |
      | 1       | 20             | 18  | 22   |
      | 2       | 30, not 40     | 27  | 33   |
      | 5       | 30, not 320    | 27  | 33   |

  # --- Nested commands (P15, P16, P17) ---------------------------------------

  @pipeline.nested-joins-unit-of-work
  Scenario: A nested command joins the active unit of work
    Given a strong command whose saga dispatches a second command from inside publishAll
    When the outer command is dispatched
    Then the nested command's pipeline does not begin, commit or roll back a unit of work
    And the nested command's events and mark commit with the outer command's writes
    But when the outer attempt rolls back, none of the nested command's events are in the store

  @pipeline.nested-eventual-joins
  Scenario: A nested command routed to the eventual pipeline joins the active unit of work too
    Given a strong command whose saga dispatches, from inside publishAll, a command routed to the EventualConsistencyPipeline
    When the outer command is dispatched
    Then the nested command's EventualConsistencyPipeline does not begin, commit or roll back a unit of work
    And the nested command's events and processed_commands mark commit with the outer command's writes
    And the nested command's pipeline does not publish its events in process
    And after its commit the outermost pipeline enqueues the nested command's events with its own
    But when the outer attempt rolls back, neither the nested command's events nor its mark are in the store

  @pipeline.nested-conflict-reruns-outer
  Scenario: A conflict in a nested command reruns the whole attempt
    Given a strong command whose saga dispatches a nested command
    And the nested command's save throws OptimisticConcurrencyError
    When the outer command is dispatched
    Then the nested withRetry runs once and rethrows the conflict unchanged
    And the outermost withRetry, which began the unit of work, rolls the whole attempt back
    And it runs the attempt again from the idempotency check
    And the outer command's events are committed with the rerun, never dropped

  @pipeline.nested-mark-in-unit
  Scenario: A nested command's mark rolls back with its unit of work
    Given a strong command whose saga dispatches a nested command
    And the outer attempt rolls back after the nested command has run
    When the outermost withRetry runs the attempt again
    Then no processed_commands mark of the nested command is left from the first attempt
    And the rerun runs the nested command again, under the same derived ID
    And it does not skip the nested command as a repeat
