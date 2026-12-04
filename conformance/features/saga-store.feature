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
    And the run's next save with expectedVersion = 2 throws OPTIMISTIC_CONCURRENCY
    But sagaStore.<call> on the saga, now <status>, changes nothing

    Examples:
      | call     | status    |
      | complete | COMPLETED |
      | fail     | FAILED    |

  @saga-store.versioned-fail-conflicts
  Scenario: A versioned fail with a stale expectedVersion conflicts
    Given a RUNNING saga stored with version 3
    When sagaStore.fail is called for it with a reason and expectedVersion = 2
    Then fail throws OPTIMISTIC_CONCURRENCY
    And the saga is left as it is

  # --- The saga record -------------------------------------------------------

  @saga-store.compensations-round-trip
  Scenario: The compensation stack saves and loads as step names
    Given a saga whose compensations are "reserve-stock" then "charge-card"
    When it is saved and loaded
    Then its compensations are the step names "reserve-stock", "charge-card", oldest first
    But a saga saved without entries loads with compensations []

  # --- Queries ---------------------------------------------------------------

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
