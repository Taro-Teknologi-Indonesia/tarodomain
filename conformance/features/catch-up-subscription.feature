Feature: Catch-up subscription
  A subscription keeps a cursor, lastSeen, in the subscriptions table
  (§18.1), moved by the SubscriptionManager (§18.2). The CronDispatcher
  reads the events after the cursor by position and hands each to its
  handler, stopping on a retryable error and skipping a non-retryable one
  (§18.3). An early saga event past its window does not hold it up (§13.3).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @catch-up.reads-by-position
  Scenario Outline: Catch-up reads the events after the cursor by position
    Given events whose appends committed in another order than their IDs were taken
    And a subscription whose lastSeen is <lastSeen>
    When the CronDispatcher runs
    Then it reads <which events>, in position order
    And an event whose ID is lower than lastSeen but whose position is higher is handled

    Examples:
      | lastSeen      | which events                                        |
      | an event's ID | the events with a higher position than that event's |
      | null          | the events from the first position                  |

  @catch-up.advance-forward-only
  Scenario: advance never moves a cursor back
    Given a subscription whose lastSeen is an event at a later position
    When advance is called with an event at an earlier position
    Then the cursor stays at the later event

  @catch-up.retryable-stops
  Scenario: A retryable error stops the subscription's pass at the event
    Given a subscription with events after its cursor
    And handling one of them throws a retryable error
    When the CronDispatcher runs
    Then the pass of that subscription stops at that event
    And the cursor stays on the event before it
    And the next run handles that event again

  @catch-up.non-retryable-skips
  Scenario: A non-retryable error skips the event
    Given a subscription with events after its cursor
    And handling one of them throws a non-retryable error
    When the CronDispatcher runs
    Then the event is skipped
    And the cursor advances past it
    And the pass goes on with the next event

  @catch-up.moves-past-dead-lettered-early
  Scenario: An early saga event past its window does not hold up the subscription
    Given a subscription whose next event is early for its saga
    And now - the event's occurredAt has reached the saga type's earlyEventWindow
    When the CronDispatcher runs
    Then the saga handler dead-letters the event with code SAGA_EVENT_EARLY and returns
    And the cursor moves past the event
    And the pass goes on with the next event
