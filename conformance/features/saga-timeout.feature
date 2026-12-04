Feature: Saga timeout
  The SagaTimeoutScheduler (§19.1) finds sagas that are RUNNING or
  COMPENSATING and have not moved since a threshold, and handles each one.
  A RUNNING saga is claimed and compensated, or failed with reason timeout
  when its type has no compensateWhenSagaTimeout. A COMPENSATING saga is
  resumed until its compensationWindow runs out, and then given up on (P20).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  Background:
    Given a saga type whose steps register compensations on its stack
    And a SagaTimeoutScheduler for it with a timeout

  # --- The SagaTimeout event (§19.2) -----------------------------------------

  @timeout.event-fields
  Scenario Outline: A SagaTimeout describes the saga it times out
    Given a timed-out saga whose currentStep is <current step> when the scheduler's query reads it
    When the scheduler makes its SagaTimeout
    Then the event carries the saga's sagaType and sagaId
    And its lastStep is <last step>, the saga's currentStep as the query read it
    And its sagaVersion is the version the scheduler's query read
    And its correlationId is the sagaId
    And the event is never stored in the event store

    Examples:
      | current step    | last step       |
      | "reserve-stock" | "reserve-stock" |
      | null            | null            |

  # --- Which sagas a scheduler handles (§19.1, §19.3) ------------------------

  @timeout.per-saga-type
  Scenario: Each scheduler times out its own saga type only
    Given a SagaTimeoutScheduler for "OrderSaga" with timeoutMs 60000
    And a SagaTimeoutScheduler for "TransferSaga" with timeoutMs 3600000
    And a RUNNING "OrderSaga" and a RUNNING "TransferSaga", both last updated 10 minutes ago
    When both schedulers run
    Then the "OrderSaga" scheduler calls loadTimedOut with sagaType "OrderSaga"
    And the "TransferSaga" scheduler calls loadTimedOut with sagaType "TransferSaga"
    And the "OrderSaga" saga is timed out
    But the "TransferSaga" saga is left as it is, since its own timeout has not passed

  @timeout.ended-before-handling
  Scenario Outline: A saga that ended between the query and the handling is left as it is
    Given a timed-out RUNNING saga whose type has compensateWhenSagaTimeout
    And another run saves the saga <status> after the scheduler's query
    When the scheduler dispatches its SagaTimeout
    Then the handler finds the saga ended, writes nothing, logs it at info level and returns
    And the scheduler does not give up on the saga
    And no dead letter is written
    And the saga stays <status>

    Examples:
      | status    |
      | COMPLETED |
      | FAILED    |

  # --- A RUNNING saga times out ----------------------------------------------

  @timeout.claims-first
  Scenario: A RUNNING saga is claimed before it is compensated
    Given a timed-out RUNNING saga whose type has compensateWhenSagaTimeout
    When the scheduler dispatches its SagaTimeout
    Then the saga is first saved COMPENSATING with expectedVersion = sagaVersion
    And that save dispatches nothing
    And only then is the compensation stack popped

  @timeout.empty-stack-claimed
  Scenario: A RUNNING saga with an empty stack is claimed, then failed, on a timeout
    Given a saga type with compensateWhenSagaTimeout
    And a RUNNING saga S at version 2 whose compensation stack is empty
    When the SagaTimeoutScheduler times S out
    Then the handler first saves S COMPENSATING with expectedVersion 2 and failureReason "timeout", dispatching nothing
    And then saves S FAILED at version 4, failureReason "timeout", with no command dispatched

  @timeout.claim-conflict-dropped
  Scenario: A saga that moved on before its claim is dropped
    Given a timed-out RUNNING saga that another run saves after the query
    When the scheduler dispatches its SagaTimeout
    Then the claim conflicts
    And the scheduler logs the conflict and drops the saga, without a retry

  @timeout.pop-conflict-not-retried
  Scenario Outline: A conflict on a pop's save is not retried
    Given a timed-out saga that is <state> with "reserve-stock" on its stack
    And another run saves the saga after <point>
    When the scheduler dispatches its SagaTimeout
    Then the save that pops "reserve-stock" conflicts
    And the handler does not reload the saga and pop again
    And the scheduler logs the conflict and leaves the saga for the next run
    And no processed_events mark is written for the SagaTimeout

    Examples:
      | state        | point                                       |
      | RUNNING      | the claim                                   |
      | COMPENSATING | the query, the saga resumed without a claim |

  @timeout.no-handler-versioned-fail
  Scenario: A RUNNING saga whose type has no timeout handler is failed
    Given a timed-out RUNNING saga whose type has no compensateWhenSagaTimeout
    When the scheduler runs
    Then the saga is failed with reason "timeout", with the version the query read
    And the entries on its stack stay in compensations, unrun
    And no dead letter is written
    But a saga that moved on after the query is left as it is

  @timeout.throw-leaves-saga
  Scenario: A retryable error leaves the saga for the next run
    Given a timed-out RUNNING saga
    And handling its SagaTimeout throws a retryable error
    When the scheduler runs
    Then the scheduler logs the error
    And the saga is left as it is, for the next run
    And it is never marked FAILED for that error

  # --- A COMPENSATING saga times out -----------------------------------------

  @timeout.resumes-compensating
  Scenario: A COMPENSATING saga within its window is resumed
    Given a timed-out COMPENSATING saga inside its compensationWindow
    When the scheduler runs
    Then no claim is saved
    And compensateWhenSagaTimeout is not called
    And the handler pops the next entry from the version the query read, dispatches its commands and saves
    And the saga stays COMPENSATING while entries remain

  @timeout.compensating-without-handler-resumed
  Scenario: A COMPENSATING saga whose type has no timeout handler is resumed too
    Given a timed-out COMPENSATING saga whose type has no compensateWhenSagaTimeout
    When the scheduler runs
    Then the saga is resumed like any other COMPENSATING saga
    And it is not failed with reason "timeout"

  @timeout.resume-saves-only-on-pop
  Scenario: A resume whose dispatch fails saves nothing
    Given a timed-out COMPENSATING saga inside its compensationWindow
    And the dispatch of the popped entry's commands fails
    When the scheduler runs
    Then nothing is saved
    And the saga's version and updatedAt are as the query read them
    And so its compensationWindow keeps running

  # --- Giving up (P20) -------------------------------------------------------

  @timeout.gives-up-past-window
  Scenario: A COMPENSATING saga past its window is given up on
    Given a COMPENSATING saga whose now - updatedAt has reached its compensationWindow
    When the scheduler runs
    Then the handler is not called
    And the saga is failed with reason "compensation-stuck", replacing the reason set when compensation began
    And its compensations keep the steps still on the stack
    And a SAGA_COMPENSATION_STUCK dead letter naming those steps is written in the same unit of work

  @timeout.gives-up-on-fatal-error
  Scenario: A non-retryable error gives up at once
    Given a timed-out saga
    And handling its SagaTimeout throws a non-retryable error
    When the scheduler runs
    Then the saga is failed with reason "compensation-stuck" at once
    And the dead letter carries the error

  @timeout.give-up-leaves-moved-saga
  Scenario Outline: Giving up leaves alone a saga that has moved on
    Given a COMPENSATING saga past its compensationWindow
    And when the scheduler reloads it to give up, the saga <has moved on>
    When the scheduler runs
    Then <what happens>
    And no dead letter is left

    Examples:
      | has moved on                     | what happens                                                |
      | has ended                        | the saga is left as it is                                   |
      | has a newer version than it read | the versioned fail conflicts and rolls back the dead letter |

  @timeout.give-up-dead-letter-fields
  Scenario Outline: The dead letter of a give-up says which saga and steps it is about
    Given a timed-out COMPENSATING saga of type "TransferSaga" with sagaId "0190a5b2-7c3e-7000-8000-0000000000aa"
    And "charge-card" then "reserve-stock" on its stack
    And the scheduler gives up on it <how>
    When the dead letter is read
    Then its handlerName is the name of TransferSaga's saga handler
    And its eventType is "SagaTimeout" and its errorCode is SAGA_COMPENSATION_STUCK
    And its payload holds sagaType "TransferSaga", sagaId "0190a5b2-7c3e-7000-8000-0000000000aa" and the steps "charge-card" and "reserve-stock"
    And its eventId is <event id>

    Examples:
      | how                                                                       | event id                                         |
      | after its SagaTimeout's handling threw a non-retryable error              | the ID of the SagaTimeout it dispatched          |
      | because its compensationWindow has run out, without dispatching a timeout | a new ID, not that of any SagaTimeout dispatched |
