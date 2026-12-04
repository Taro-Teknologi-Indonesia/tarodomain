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

  # --- Nested commands (P15, P16, P17) ---------------------------------------

  @pipeline.nested-joins-unit-of-work
  Scenario: A nested command joins the active unit of work
    Given a strong command whose saga dispatches a second command from inside publishAll
    When the outer command is dispatched
    Then the nested command's pipeline does not begin, commit or roll back a unit of work
    And the nested command's events and mark commit with the outer command's writes
    But when the outer attempt rolls back, none of the nested command's events are in the store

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
