Feature: Saga store
  The SagaStoreAdapter (§9.1) keeps each saga's record (§9.2): its state,
  status, currentStep, compensation stack and version. Every save is
  versioned: it writes only if the stored version equals expectedVersion,
  and stores expectedVersion + 1; complete and fail bump the version too.
  A stale write is OPTIMISTIC_CONCURRENCY, never a last-writer-wins upsert (P1).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Versioned save --------------------------------------------------------

  @saga-store.new-saga-version-1
  Scenario: Saving a new saga creates it with version 1
    Given a saga that has no row
    When sagaStore.save is called with expectedVersion = 0
    Then the saga is stored
    And its version is 1

  @saga-store.new-saga-exists-conflicts
  Scenario: Saving a new saga over an existing row conflicts
    Given a saga that already has a row
    When sagaStore.save is called for it with expectedVersion = 0
    Then save throws OPTIMISTIC_CONCURRENCY
    And the row is unchanged

  @saga-store.stale-save-conflicts
  Scenario: A save with a stale expectedVersion writes nothing
    Given a saga stored with version 3
    When sagaStore.save is called with expectedVersion = 2
    Then nothing is written
    And save throws OPTIMISTIC_CONCURRENCY, category concurrency, retryable
    And its context carries sagaType, sagaId, expectedVersion = 2 and actualVersion = 3

  @saga-store.save-bumps-version
  Scenario: Each successful save stores expectedVersion + 1
    Given a saga stored with version 1
    When sagaStore.save is called with expectedVersion = 1
    And sagaStore.save is called again with expectedVersion = 2
    Then the saga's version is 3

  # --- complete and fail -----------------------------------------------------

  @saga-store.complete-and-fail-bump-version
  Scenario Outline: complete and fail set the status and bump the version
    Given a RUNNING saga stored with version 2
    And a run that loaded it at version 2
    When sagaStore.<call> is called for it
    Then the saga is <status> with version 3
    And it loads with <field>
    And the run's next save with expectedVersion = 2 throws OPTIMISTIC_CONCURRENCY
    But sagaStore.<call> on the saga, now <status>, changes nothing

    Examples:
      | call                         | status    | field                   |
      | complete                     | COMPLETED | completedAt set         |
      | fail, with reason "timeout", | FAILED    | failureReason "timeout" |

  @saga-store.complete-or-fail-ended-or-missing
  Scenario Outline: complete and fail on a saga with the other terminal status, or none stored, throw and change nothing
    Given <saga>
    When sagaStore.<call> is called for it
    Then it throws <error>
    And <after>

    Examples:
      | saga                                   | call                         | error                     | after                                                            |
      | a FAILED saga stored with version 3    | complete                     | SagaAlreadyCompletedError | the saga is still FAILED, at version 3, with no completedAt      |
      | a COMPLETED saga stored with version 3 | fail, with reason "timeout", | SagaAlreadyCompletedError | the saga is still COMPLETED, at version 3, with no failureReason |
      | a saga ID with no row                  | complete                     | SagaNotStartedError       | the saga still has no row                                        |
      | a saga ID with no row                  | fail, with reason "timeout", | SagaNotStartedError       | the saga still has no row                                        |

  @saga-store.versioned-fail-conflicts
  Scenario Outline: A versioned fail with a stale expectedVersion conflicts, whatever the saga's status
    Given a <status> saga stored with version 3
    When sagaStore.fail is called for it with a reason and expectedVersion = 2
    Then fail throws OPTIMISTIC_CONCURRENCY, since it checks the version first
    And the saga is left as it is

    Examples:
      | status    |
      | RUNNING   |
      | FAILED    |
      | COMPLETED |

  # --- The saga record -------------------------------------------------------

  @saga-store.started-at-kept
  Scenario Outline: startedAt is kept by every later write, and updatedAt advances
    Given a saga that loads with startedAt S and updatedAt U after its first save
    When later <write>
    Then the saga loads with startedAt S
    And with an updatedAt later than U

    Examples:
      | write                                                    |
      | sagaStore.save is called for it with expectedVersion = 1 |
      | sagaStore.complete is called for it                      |
      | sagaStore.fail is called for it with a reason            |

  @saga-store.null-current-step
  Scenario: A null currentStep saves and loads as null
    Given a new saga whose currentStep is null
    When it is saved and loaded
    Then its currentStep is null
    And in a SQL store its current_step column holds ''
    But a saga saved with currentStep "withdraw" loads with currentStep "withdraw"

  @saga-store.compensations-round-trip
  Scenario: The compensation stack saves and loads as step names
    Given a saga whose compensations are "reserve-stock" then "charge-card"
    When it is saved and loaded
    Then its compensations are the step names "reserve-stock", "charge-card", oldest first
    But a saga saved without entries loads with compensations []

  # --- Queries ---------------------------------------------------------------

  @saga-store.load-by-correlation-id
  Scenario: loadByCorrelationId finds a saga by the correlation ID that is its sagaId
    Given a saga of type "TransferSaga" saved with sagaId and correlationId C
    Then loadByCorrelationId("TransferSaga", C) returns it
    And loadByCorrelationId("OrderSaga", C) returns null
    And loadByCorrelationId("TransferSaga", another ID) returns null

  @saga-store.load-timed-out
  Scenario: loadTimedOut finds RUNNING and COMPENSATING sagas older than the threshold
    Given sagas of each status, some updated before a threshold and some after
    When sagaStore.loadTimedOut is called with the threshold
    Then it returns the RUNNING and COMPENSATING sagas updated before the threshold
    And each record carries its version
    And it never returns a COMPLETED or FAILED saga, nor one updated after the threshold

  @saga-store.load-by-status-ordered
  Scenario: loadByStatus returns one status's sagas oldest first
    Given several RUNNING sagas updated at different times, and sagas of other statuses
    When sagaStore.loadByStatus is called with RUNNING
    Then it returns only the RUNNING sagas
    And they are ordered by updated_at ascending

  @saga-store.load-timed-out-max-count
  Scenario: loadTimedOut returns at most maxCount sagas, oldest updated_at first
    Given 5 RUNNING sagas S1 to S5 updated before a threshold, S1 the most recently and S5 the longest ago, and started in the order S1 to S5
    When sagaStore.loadTimedOut is called with the threshold and maxCount 2
    Then it returns 2 sagas: S5, then S4

  @saga-store.query-paging
  Scenario: loadByStatus pages with maxCount and offset; loadTimedOut reads at most 100 and always from the oldest
    Given 120 RUNNING sagas updated before a threshold, at different times
    When sagaStore.loadByStatus is called with RUNNING and no options
    Then it returns the 100 oldest by updated_at
    And with { maxCount: 10, offset: 100 } it returns the 101st to 110th oldest
    When sagaStore.loadTimedOut is called with the threshold and no maxCount
    Then it returns the 100 oldest
    When it is called again, with nothing changed in between
    Then it returns the same 100, from the oldest again

  @saga-store.queries-filter-by-type
  Scenario Outline: loadByStatus and loadTimedOut given a sagaType return only that type's sagas
    Given RUNNING sagas of type "TransferSaga" and of type "OrderSaga", all updated before a threshold
    When <query> is called with the option sagaType "TransferSaga"
    Then it returns only the RUNNING TransferSagas
    And without a sagaType it returns the sagas of both types

    Examples:
      | query                                     |
      | sagaStore.loadByStatus with RUNNING       |
      | sagaStore.loadTimedOut with the threshold |

  # --- delete and count ------------------------------------------------------

  @saga-store.delete-and-count
  Scenario: count counts sagas by type and status, and delete removes one
    Given 2 RUNNING and 1 COMPLETED sagas of type "TransferSaga", and 1 RUNNING saga of type "OrderSaga"
    Then count() returns 4
    And count("TransferSaga") returns 3
    And count("TransferSaga", RUNNING) returns 2
    When delete is called for one of the RUNNING TransferSagas
    Then load for it returns null
    And count("TransferSaga", RUNNING) returns 1
