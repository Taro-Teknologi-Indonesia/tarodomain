Feature: Dead letters
  The DeadLetterStore (§21.1) quarantines what a handler could not handle,
  under an auto-numbered id that is never reused (§27.1). The
  DeadLetterWriter (§21.2) writes an entry once retries are exhausted, and
  replay(id) runs the entry's handler again: on an event loaded by ID, or,
  for a SAGA_COMPENSATION_STUCK entry, on the saga's remaining compensations.
  A RetryPolicy (§21.3) retries a single call in process. The cleanup job
  (§21.1) deletes processed_commands, processed_events and dead letters
  past their retention.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- The store -------------------------------------------------------------

  @dead-letters.write-and-read
  Scenario: A written entry can be found and deleted
    Given a dead letter written for an event ID and a handler name
    When it is looked up, and then delete is called with its id
    Then before the delete, get with that event ID and handler name finds it
    And getById with its id finds it
    And list for the handler name includes it
    But after the delete, none of them finds it

  @dead-letters.ids-never-reused
  Scenario: A deleted entry's id is never given again
    Given a dead letter that was written and then deleted
    When another dead letter is written
    Then its id is not the deleted entry's id

  @dead-letters.count
  Scenario: count counts all dead letters, or one handler's
    Given 2 dead letters for handler "BalanceProjection" and 1 for handler "TransferSaga"
    When count is called without a handler name, and with "BalanceProjection"
    Then without a handler name it returns 3
    And with "BalanceProjection" it returns 2

  @dead-letters.delete-old
  Scenario: deleteOld removes dead letters created before the given time
    Given 2 dead letters created before a time and 1 after it
    When deleteOld is called with that time
    Then it returns 2
    And only the dead letter created after it remains

  @dead-letters.cleanup-job
  Scenario Outline: The cleanup job deletes what is past each retention
    Given an app built with <retention>
    When the cleanup job runs once at time now
    Then it calls processedCommands.deleteOld(<commands>)
    And it calls processedEvents.deleteOld(<events>)
    And it calls deadLetters.deleteOld(<letters>)
    When two runs of the cleanup job start at once
    Then neither fails, and the rows left are those one run leaves

    Examples:
      | retention                                                                                            | commands     | events        | letters       |
      | no retention set                                                                                     | now − 7 days | now − 30 days | now − 30 days |
      | a retention of 1 day for processed commands, 2 days for processed events and 3 days for dead letters | now − 1 day  | now − 2 days  | now − 3 days  |

  # --- Replay ----------------------------------------------------------------

  @dead-letters.on-failure
  Scenario Outline: onFailure decides between retrying and dead-lettering
    Given maxDeliveries is 5
    And a handler that failed on an event with <error>, for the <deliveries>th time
    When DeadLetterWriter.onFailure is called
    Then it returns <decision>
    And <dead letter>

    Examples:
      | error                 | deliveries | decision      | dead letter                                                                                                                       |
      | a non-retryable error | 1          | dead-lettered | a dead letter holds the handler name, the event's ID and type, the event as payload, the error's code and message, and attempts 1 |
      | SAGA_EVENT_EARLY      | 9          | retry         | no dead letter is written                                                                                                         |
      | a retryable error     | 4          | retry         | no dead letter is written                                                                                                         |
      | a retryable error     | 5          | dead-lettered | a dead letter holds the handler name, the event's ID and type, the event as payload, the error's code and message, and attempts 5 |

  @dead-letters.replay
  Scenario Outline: Replaying an entry hands its event to the named handler
    Given a dead letter for an event and a handler
    And the handler now <outcome>
    When replay is called with the entry's id
    Then the event is loaded from the event store by its ID
    And handed to the handler named in the entry
    And the entry <after>

    Examples:
      | outcome  | after                     |
      | succeeds | is deleted                |
      | fails    | stays, with the new error |

  @dead-letters.replay-marked-is-repeat
  Scenario: Replaying an event the handler has since marked is a repeat
    Given a dead letter for an event and the projection "BalanceProjection"
    And "BalanceProjection" has since handled the event and marked it in processed_events
    When replay is called with the entry's id
    Then the projection does not apply the event again
    And the entry is deleted, as on success

  @dead-letters.replay-compensation-stuck
  Scenario Outline: Replaying a stuck compensation runs the steps still on the stack
    Given a FAILED saga whose compensations still hold "reserve-stock" then "charge-card"
    And a SAGA_COMPENSATION_STUCK dead letter for it
    And compensating "reserve-stock" now <outcome>
    When replay is called with the entry's id
    Then the saga handler runs "charge-card" first, then "reserve-stock"
    And each step that succeeds is removed from compensations with a versioned save
    And the saga stays FAILED
    And the entry <after>

    Examples:
      | outcome  | after                                                         |
      | succeeds | is deleted                                                    |
      | fails    | stays, with the new error, and "charge-card" is off the stack |

  # --- RetryPolicy (§21.3) ---------------------------------------------------

  @dead-letters.retry-policy-defaults
  Scenario Outline: A default RetryPolicy retries a single call 3 times
    Given a RetryPolicy with its defaults
    And an operation that <fails how>
    When withRetry runs the operation
    Then the operation is called <calls>
    And <outcome>

    Examples:
      | fails how                                         | calls   | outcome                                                                                                                                          |
      | fails with a retryable error every time           | 4 times | it waits 100, 200 and 400 ms, each within ±10%, before the retries, then throws the last error, since shouldRetry is false past the last attempt |
      | fails with a retryable error twice, then succeeds | 3 times | it waits 100 and 200 ms, each within ±10%, before the retries, and returns the result                                                            |
      | fails with a non-retryable error                  | once    | it throws that error, and shouldRetry returns false for it                                                                                       |
