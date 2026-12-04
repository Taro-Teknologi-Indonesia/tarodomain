Feature: Saga event handler
  A saga is a ProcessManager (§13.1) whose transitions the SagaStateMachine
  checks (§13.2). The SagaEventHandler (§13.3) loads it, checks each event
  against its declared steps, handles it, and finishes it with a versioned
  sagaStore.save and its processed_events mark in one write (§14.2).
  Compensation pops the CompensationStack one entry per save (§13.5).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Declaring a saga type (§13.1, §29.1) ----------------------------------

  @saga.steps-undeclared-fails-build
  Scenario Outline: A saga type whose steps are not declared fails the build
    Given a saga type where <fault>
    When the app is built
    Then build() fails with SAGA_STEPS_UNDECLARED
    And the error names the saga type and each event at fault
    But its starting event and SagaTimeout need no step in stepOf

    Examples:
      | fault                                                       |
      | no steps are declared                                       |
      | the event of a continueWhen handler has no step in stepOf   |
      | the event of a compensateWhen handler has no step in stepOf |
      | the event of a completedWhen handler has no step in stepOf  |
      | stepOf names a step that is not in steps                    |

  @saga.compensation-window
  Scenario Outline: The compensationWindow defaults from the timeout and must outlast it
    Given a saga type with a timeout of <timeout> and <window>
    When the app is built
    Then <result>

    Examples:
      | timeout  | window                             | result                                   |
      | 1 hour   | no compensationWindow declared     | its compensationWindow is 24 hours       |
      | 20 hours | no compensationWindow declared     | its compensationWindow is 40 hours       |
      | 1 hour   | a compensationWindow of 1 hour     | build() fails with INVALID_CONFIGURATION |
      | 1 hour   | a compensationWindow of 30 minutes | build() fails with INVALID_CONFIGURATION |

  @saga.unknown-compensation-invalid
  Scenario: Registering a compensation that has no factory is a configuration error
    Given a saga type that declares a compensation factory for step "debit" only
    When a handler calls registerCompensation("credit")
    Then it fails with INVALID_CONFIGURATION

  # --- Starting a saga and its state machine (§13.2, §13.3) -------------------

  @saga.starts-with-version-1
  Scenario: A starting event creates the saga at version 1
    Given no saga is stored for the event's correlationId
    When an event with a startsWhen handler is handled
    Then the saga is created and saved with expectedVersion 0, so it is stored at version 1
    And the save and the event's processed_events mark are one write

  @saga.no-start-skips
  Scenario: An event for a saga that doesn't exist and doesn't start one is skipped
    Given no saga is stored for the event's correlationId
    When an event with no startsWhen handler is handled
    Then the handler skips the event
    And no saga is created

  @saga.state-machine
  Scenario Outline: The SagaStateMachine allows only the transitions of its table
    Given a saga in state <state>
    When handle(event) is called with <event>
    Then <outcome>

    Examples:
      | state        | event                  | outcome                                                      |
      | INITIAL      | a startsWhen event     | the saga is RUNNING                                          |
      | INITIAL      | a continueWhen event   | it throws SagaNotStartedError (SAGA_NOT_STARTED)             |
      | INITIAL      | a compensateWhen event | it throws SagaNotStartedError (SAGA_NOT_STARTED)             |
      | INITIAL      | a completedWhen event  | it throws SagaNotStartedError (SAGA_NOT_STARTED)             |
      | RUNNING      | a continueWhen event   | the saga stays RUNNING                                       |
      | RUNNING      | a compensateWhen event | the saga is COMPENSATING                                     |
      | RUNNING      | a completedWhen event  | the saga is COMPLETED                                        |
      | RUNNING      | a startsWhen event     | it throws SagaAlreadyStartedError (SAGA_ALREADY_STARTED)     |
      | COMPENSATING | a continueWhen event   | the saga stays COMPENSATING: the late step is held           |
      | COMPENSATING | a compensateWhen event | the saga stays COMPENSATING                                  |
      | COMPENSATING | a completedWhen event  | the saga stays COMPENSATING: the late step is held           |
      | COMPENSATING | a startsWhen event     | it throws SagaAlreadyStartedError (SAGA_ALREADY_STARTED)     |
      | COMPLETED    | any event              | it throws SagaAlreadyCompletedError (SAGA_ALREADY_COMPLETED) |
      | FAILED       | a continueWhen event   | the saga stays FAILED: the late step is undone               |
      | FAILED       | a completedWhen event  | the saga stays FAILED: the late step is undone               |
      | FAILED       | a startsWhen event     | it throws SagaAlreadyCompletedError (SAGA_ALREADY_COMPLETED) |
      | FAILED       | a compensateWhen event | it throws SagaAlreadyCompletedError (SAGA_ALREADY_COMPLETED) |

  @saga.unhandled-event-ignored
  Scenario Outline: An event no handler takes is ignored by a stored saga, with no write
    Given a saga type with no handler for event X
    And <saga>
    When the saga handler handles X
    Then <outcome>
    When X is delivered again
    Then it is handled the same way, and still nothing is written

    Examples:
      | saga                                                   | outcome                                                                                      |
      | a RUNNING saga just started, whose currentStep is null | handle returns [], no command is dispatched, nothing is saved or marked, and X is acked      |
      | a RUNNING saga whose currentStep is "debit"            | handle returns [], no command is dispatched, nothing is saved or marked, and X is acked      |
      | a COMPENSATING saga                                    | handle returns [], no command is dispatched, nothing is saved or marked, and X is acked      |
      | no saga stored for X's saga ID                         | the handler skips X, as for any event that starts no saga: no saga is created and X is acked |

  @saga.handler-priority
  Scenario Outline: When an event matches handlers of two kinds, the higher kind runs
    Given a saga type with both a <higher> and a <lower> handler for event X
    And a RUNNING saga of that type, for which X reports on the step after its currentStep
    When the saga handler handles X
    Then only the <higher> handler runs

    Examples:
      | higher         | lower          |
      | completedWhen  | compensateWhen |
      | compensateWhen | continueWhen   |
      | continueWhen   | startsWhen     |

  @saga.start-or-continue
  Scenario Outline: An event that both starts and continues a saga starts it when none is stored
    Given a saga type whose steps are "reserve", "debit", "credit"
    And <handlers>
    And <stored>
    When the saga handler handles X
    Then <outcome>

    Examples:
      | handlers                                                                            | stored                                                           | outcome                                                                          |
      | a startsWhen and a continueWhen handler for event X, which stepOf maps to "reserve" | no saga stored for X's saga ID                                   | only the startsWhen handler runs, and the saga is saved RUNNING at version 1     |
      | a startsWhen and a continueWhen handler for event X, which stepOf maps to "reserve" | a RUNNING saga stored for X's saga ID, whose currentStep is null | only the continueWhen handler runs, and the saga stays RUNNING                   |
      | only a startsWhen handler for event X                                               | a RUNNING saga stored for X's saga ID                            | it throws SagaAlreadyStartedError (SAGA_ALREADY_STARTED), and nothing is written |

  @saga.ended-saga-acked
  Scenario Outline: An event for an ended saga is acked and logged, never dead-lettered
    Given <saga>
    When the saga handler handles <event>
    Then saga.handle throws SagaAlreadyCompletedError, and the handler doesn't let it out
    And the handler logs the event at info level and returns
    And nothing is written: no save and no processed_events mark
    And the event is acked and no dead letter is written

    Examples:
      | saga             | event                                      |
      | a COMPLETED saga | a continueWhen event                       |
      | a COMPLETED saga | a completedWhen event                      |
      | a COMPLETED saga | a compensateWhen event                     |
      | a FAILED saga    | a compensateWhen event                     |
      | a FAILED saga    | a startsWhen event                         |
      | a FAILED saga    | an event no handler of its saga type takes |

  # --- Early events (§13.3) ---------------------------------------------------

  @saga.early-event-retryable
  Scenario: An event for a step after the next one is early
    Given a saga type whose steps are "reserve", "debit", "credit"
    And a RUNNING saga of that type whose currentStep is "reserve"
    When an event that stepOf maps to "credit" is handled
    Then it throws SagaEventEarlyError with code SAGA_EVENT_EARLY, retryable
    And the error's context has the sagaType, the sagaId, eventStep "credit" and currentStep "reserve"
    And nothing is written and the event is not marked

  @saga.early-event-boundaries
  Scenario Outline: Only an event more than one step ahead of a RUNNING saga's currentStep is early
    Given a saga type whose steps are "reserve", "debit", "credit"
    And a <status> saga of that type whose currentStep is <currentStep>
    When <event> is handled
    Then it is not early (<why>): no SagaEventEarlyError is thrown
    And <handled>

    Examples:
      | status       | currentStep | event                                               | why                     | handled                             |
      | RUNNING      | null        | an event that stepOf maps to "reserve"              | n = c + 1               | the event is handled as usual       |
      | RUNNING      | "reserve"   | an event that stepOf maps to "debit"                | n = c + 1               | the event is handled as usual       |
      | RUNNING      | "debit"     | an event that stepOf maps to "debit"                | n = c                   | the event is handled as usual       |
      | RUNNING      | "debit"     | an event that stepOf maps to "reserve"              | n < c                   | the event is handled as usual       |
      | RUNNING      | null        | a SagaTimeout                                       | no step                 | the event is handled as usual       |
      | COMPENSATING | null        | a continueWhen event that stepOf maps to "credit"   | the saga is not RUNNING | it is a late step, held             |
      | COMPENSATING | null        | a completedWhen event that stepOf maps to "credit"  | the saga is not RUNNING | it is a late step, held             |
      | COMPENSATING | null        | a compensateWhen event that stepOf maps to "credit" | the saga is not RUNNING | the compensateWhen handler takes it |
      | FAILED       | null        | a continueWhen event that stepOf maps to "credit"   | the saga is not RUNNING | it is a late step, undone           |

  @saga.early-event-window
  Scenario Outline: An early event past its saga type's earlyEventWindow is dead-lettered
    Given a saga type with <window>
    And an early event whose now - occurredAt has reached <age>
    When the event is handled
    Then <outcome>

    Examples:
      | window                                                     | age        | outcome                                                                                                                                          |
      | no earlyEventWindow declared, so the default of 15 minutes | 15 minutes | it is dead-lettered with code SAGA_EVENT_EARLY, nothing else is written, the event is not marked, and the handler returns, so the event is acked |
      | an earlyEventWindow of 5 minutes                           | 5 minutes  | it is dead-lettered with code SAGA_EVENT_EARLY, nothing else is written, the event is not marked, and the handler returns, so the event is acked |
      | an earlyEventWindow of 30 minutes                          | 15 minutes | it throws SagaEventEarlyError and is not dead-lettered; nothing is written and the event is not marked                                           |

  # --- Finishing an event (§13.3, §14.2) --------------------------------------

  @saga.save-and-mark-one-write
  Scenario: The save that finishes an event and its mark are one write
    Given a RUNNING saga
    When an event for its next step is handled
    Then sagaStore.save, with the version the handler loaded, and the event's processed_events mark are one write
    And a crash during that write leaves both stored or neither

  @saga.mark-rejected-is-repeat
  Scenario: An event another run has marked first is acked as a repeat
    Given a RUNNING saga and an event that is not yet marked
    And another run marks the event before this run finishes it
    When this run finishes the event
    Then the mark's key rejects the write
    And nothing is saved
    And the event is acked as a repeat, without being handled again

  @saga.strong-mark-rejected-reruns
  Scenario: A rejected saga mark inside a strong command's unit of work reruns the attempt
    Given a strong command whose publishAll runs a saga handler in the command's unit of work
    And the key of processed_events rejects the event's mark when the handler finishes the event
    When the command is dispatched
    Then the saga handler throws OptimisticConcurrencyError, and does not ack the event as a repeat
    And the outermost withRetry, which began the unit of work, rolls the whole attempt back
    And it runs the attempt again from the idempotency check

  @saga.dispatch-failure-saves-nothing
  Scenario Outline: Outside a unit of work a failed dispatch saves nothing
    Given <saga>, handled outside a unit of work
    And a <handler> event whose <commands> dispatch fails
    When the saga handler handles the event
    Then <not saved>
    And the event is not marked
    And the error goes up, so the event is not acked
    And the next delivery handles the event with <as before>

    Examples:
      | saga                                                                           | handler        | commands                          | not saved                                                                | as before                           |
      | a RUNNING saga stored at version 3                                             | continueWhen   | commands'                         | the saga is not saved and stays at version 3                             | the saga as it was before           |
      | a RUNNING saga stored at version 3                                             | completedWhen  | commands'                         | the saga is not saved and stays at version 3                             | the saga as it was before           |
      | no saga stored for the event's saga ID                                         | startsWhen     | commands'                         | no saga is saved, so none is stored                                      | no saga stored, and starts the saga |
      | a RUNNING saga stored at version 3, whose compensations are "reserve", "debit" | compensateWhen | first entry's ("debit") commands' | the saga is not saved and stays at version 3, RUNNING, with both entries | the saga as it was before           |

  @saga.conflict-reloads
  Scenario: A save conflict outside a unit of work reloads the saga and handles the event again
    Given a RUNNING saga handled outside a unit of work
    And another run saves the saga after this run loads it
    When this run saves the saga with the version it loaded
    Then the save throws OptimisticConcurrencyError
    And the handler reloads the saga, with the other run's change, and handles the event again
    And the commands it dispatches again have the IDs of those it sent before, so they are dropped as duplicates

  @saga.conflict-retries-exhausted
  Scenario: When the conflict retries run out the error goes up and the event is not acked
    Given a RUNNING saga handled outside a unit of work
    And another run saves the saga each time after this run loads it, so every save conflicts
    When the saga handler handles an event
    Then it reloads the saga and handles the event again, up to the default 3 retries
    And after the last retry the OptimisticConcurrencyError goes up
    And the event is not marked and not acked, so the queue delivers it again

  @saga.ends-in-the-save
  Scenario Outline: Ending a saga is written by its versioned save
    Given a RUNNING saga
    When <event> is handled
    Then the versioned sagaStore.save writes the status <status> with <field>
    And no separate complete or fail call is made

    Examples:
      | event                                                      | status    | field         |
      | a completedWhen event                                      | COMPLETED | completedAt   |
      | a compensateWhen event, whose last pop leaves the stack [] | FAILED    | failureReason |

  @saga.current-step-after-save
  Scenario Outline: currentStep moves only with a step's success on a RUNNING saga
    Given a saga type whose steps are "reserve", "debit", "credit"
    And <saga>
    When <event> is handled
    Then after it, the stored saga's currentStep is <currentStep>

    Examples:
      | saga                                               | event                                                         | currentStep                         |
      | no saga stored for the event's saga ID             | the starting event                                            | null                                |
      | a RUNNING saga whose currentStep is "reserve"      | a continueWhen event that stepOf maps to "debit"              | "debit"                             |
      | a RUNNING saga whose currentStep is "debit"        | a completedWhen event that stepOf maps to "credit"            | "credit", and the saga is COMPLETED |
      | a RUNNING saga whose currentStep is "reserve"      | a compensateWhen event that stepOf maps to "debit"            | "reserve", as it was                |
      | a COMPENSATING saga whose currentStep is "reserve" | a continueWhen event that stepOf maps to "debit", a late step | "reserve", as it was                |
      | a FAILED saga whose currentStep is "reserve"       | a continueWhen event that stepOf maps to "debit", a late step | "reserve", as it was                |

  @saga.failure-reason
  Scenario Outline: failureReason is set by the save that makes the saga COMPENSATING and kept on FAILED
    Given a RUNNING saga whose compensations are <stack>
    When <event> is handled
    Then <first save>
    And the saga ends FAILED with failureReason <reason>

    Examples:
      | stack              | event                                                         | first save                                                                                   | reason        |
      | "reserve", "debit" | a compensateWhen event whose eventName is "DebitFailed"       | the save that makes the saga COMPENSATING, with ["reserve"], has failureReason "DebitFailed" | "DebitFailed" |
      | "reserve", "debit" | a SagaTimeout, its saga type having compensateWhenSagaTimeout | the claim that saves the saga COMPENSATING has failureReason "timeout"                       | "timeout"     |
      | empty              | a compensateWhen event whose eventName is "DebitFailed"       | the saga goes straight to FAILED, never saved COMPENSATING                                   | "DebitFailed" |

  # --- Compensation (§13.3, §13.5) --------------------------------------------

  @saga.compensation-one-entry-per-save
  Scenario: Compensation pops and saves one entry at a time
    Given a RUNNING saga outside a unit of work whose compensations are "reserve", "debit"
    When a compensateWhen event is handled
    Then the handler pops "debit", dispatches its factory's commands and saves the saga with ["reserve"]
    And then pops "reserve", dispatches its factory's commands and saves the saga with []
    And each save is versioned with the version of the save before it
    And only the last save makes the saga FAILED and carries the event's processed_events mark

  @saga.compensation-resumes
  Scenario: A redelivered event resumes compensation at the entry it crashed on
    Given a saga being compensated whose stack is saved as "reserve", "debit"
    And the run crashed after dispatching the commands of "debit" and before saving its pop
    When the compensateWhen event is delivered again
    Then the handler pops "debit" again
    And it resends that entry's commands with the IDs they had, so they are duplicates

  @saga.empty-stack-fails
  Scenario: A saga with an empty stack when compensation starts goes straight to FAILED
    Given a RUNNING saga whose compensation stack is empty
    When a compensateWhen event is handled
    Then no compensating command is dispatched
    And the saga is saved FAILED

  @saga.factory-gets-state-at-pop
  Scenario: A compensation factory gets the saga's state at the pop
    Given a step that registers its compensation while the saga's state has amount 100
    And a later step that changes the state's amount to 80
    When that entry is popped
    Then its factory is called with the saga's state as loaded then, with amount 80

  # --- Late steps (§13.2) -----------------------------------------------------

  @saga.late-step-held
  Scenario Outline: A late step on a COMPENSATING saga is held
    Given a COMPENSATING saga
    When a <handler> event reports a late step
    Then the handler runs, and its registerCompensation puts the step's entry on top of the stack
    And none of the commands the handler returns are dispatched
    And the saga is not completed
    And the handler compensates as for compensateWhen, popping the step's entry first

    Examples:
      | handler       |
      | continueWhen  |
      | completedWhen |

  @saga.late-step-undone
  Scenario Outline: A late step on a FAILED saga is undone
    Given a FAILED saga
    When a <handler> event reports a late step
    Then the commands of the factory of the compensation the handler registers are dispatched, and nothing else
    And their IDs are derived for a late step, from the saga type, the sagaId, the step's name and the command's index
    And the saga stays FAILED, unchanged
    And the event is marked processed and acked

    Examples:
      | handler       |
      | continueWhen  |
      | completedWhen |

  # --- Inside a unit of work (§13.3) ------------------------------------------

  @saga.strong-saves-before-dispatch
  Scenario: Inside a unit of work the handler saves before it dispatches
    Given the handler has joined a strong command's active unit of work
    When it handles an event
    Then it saves the saga and marks the event before it dispatches the commands
    And when it compensates, it saves each pop before it dispatches that entry's commands

  @saga.strong-early-fails-command
  Scenario: An event still early inside a unit of work fails the command
    Given the handler has joined a strong command's active unit of work
    And an event that is still early there
    When the handler handles it
    Then it throws SagaEventEarlyError
    And the outermost withRetry doesn't retry it, since it retries only OptimisticConcurrencyError
    And the command fails

  @saga.strong-conflict-reruns-outer
  Scenario: A saga save conflict inside a strong command reruns the whole attempt
    Given a strong command whose publishAll runs a saga handler in the command's unit of work
    And the saga's versioned save throws OptimisticConcurrencyError, since another run saved the saga
    When the command is dispatched
    Then the saga handler does not reload the saga in place: its withRetry runs once and rethrows the conflict unchanged
    And the outermost withRetry, which began the unit of work, rolls the whole attempt back
    And it runs the attempt again from the idempotency check
    And in the rerun the saga handler loads the saga as now stored, with the other run's save

  # --- Rebuilding a saga (§20.2) ----------------------------------------------

  @saga.rebuild-dispatches-nothing
  Scenario: SagaRebuilder rebuilds a saga without dispatching commands
    Given a saga whose stored state is corrupted
    When SagaRebuilder.rebuildInstance runs for its sagaId
    Then the saga and its processed_events marks are deleted
    And each event of eventStore.loadByCorrelationId(sagaId) is replayed through a SagaEventHandler with a NullCommandDispatcher
    And the saga's state is reconstructed
    But no command is dispatched
