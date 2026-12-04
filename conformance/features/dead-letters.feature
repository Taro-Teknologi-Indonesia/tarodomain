Feature: Dead letters
  The DeadLetterStore (§21.1) quarantines what a handler could not handle,
  under an auto-numbered id that is never reused (§27.1). The
  DeadLetterWriter (§21.2) writes an entry once retries are exhausted, and
  replay(id) runs the entry's handler again: on an event loaded by ID, or,
  for a SAGA_COMPENSATION_STUCK entry, on the saga's remaining compensations.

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
