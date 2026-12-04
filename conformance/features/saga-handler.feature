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
  Scenario Outline: An event no handler takes is ignored by a stored saga
    Given a saga type with no handler for event X
    And <saga>
    When the saga handler handles X
    Then <outcome>

    Examples:
      | saga                                                   | outcome                                                                                       |
      | a RUNNING saga just started, whose currentStep is null | handle returns [], no command is dispatched, the saga is not saved, and X is marked and acked |
      | a RUNNING saga whose currentStep is "debit"            | handle returns [], no command is dispatched, the saga is not saved, and X is marked and acked |
      | a COMPENSATING saga                                    | handle returns [], no command is dispatched, the saga is not saved, and X is marked and acked |
      | no saga stored for X's saga ID                         | it throws SagaNotStartedError (SAGA_NOT_STARTED)                                              |

  # --- Early events (§13.3) ---------------------------------------------------

  @saga.early-event-retryable
  Scenario: An event for a step after the next one is early
    Given a saga type whose steps are "reserve", "debit", "credit"
    And a saga of that type whose currentStep is "reserve"
    When an event that stepOf maps to "credit" is handled
    Then it throws SagaEventEarlyError with code SAGA_EVENT_EARLY, retryable
    And the error's context has the sagaType, the sagaId, eventStep "credit" and currentStep "reserve"
    And nothing is written and the event is not marked

  @saga.early-event-window
  Scenario: An early event past its earlyEventWindow is dead-lettered
    Given a saga type with the default earlyEventWindow of 15 minutes
    And an early event whose now - occurredAt has reached 15 minutes
    When the event is handled
    Then it is dead-lettered with code SAGA_EVENT_EARLY
    And nothing else is written, and the event is not marked
    And the handler returns, so the event is acked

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

  @saga.conflict-reloads
  Scenario: A save conflict outside a unit of work reloads the saga and handles the event again
    Given a RUNNING saga handled outside a unit of work
    And another run saves the saga after this run loads it
    When this run saves the saga with the version it loaded
    Then the save throws OptimisticConcurrencyError
    And the handler reloads the saga, with the other run's change, and handles the event again
    And the commands it dispatches again have the IDs of those it sent before, so they are dropped as duplicates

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

  # --- Rebuilding a saga (§20.2) ----------------------------------------------

  @saga.rebuild-dispatches-nothing
  Scenario: SagaRebuilder rebuilds a saga without dispatching commands
    Given a saga whose stored state is corrupted
    When SagaRebuilder.rebuildInstance runs for its sagaId
    Then the saga and its processed_events marks are deleted
    And each event of eventStore.loadByCorrelationId(sagaId) is replayed through a SagaEventHandler with a NullCommandDispatcher
    And the saga's state is reconstructed
    But no command is dispatched
