Feature: Catch-up subscription
  A subscription keeps a cursor, lastSeen and lastPosition, in the
  subscriptions table (§18.1), moved by the SubscriptionManager (§18.2). The
  CronDispatcher reads the events after lastPosition and hands each to its
  handler, stopping on a retryable error and skipping a non-retryable one
  (§18.3). An early saga event past its window does not hold it up (§13.3).
  The BackpressureController bounds a run (§18.4), and two runs that
  overlap stay correct through processed_events (§24.4.2).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @catch-up.reads-by-position
  Scenario Outline: Catch-up reads the events after the cursor's lastPosition
    Given events whose appends committed in another order than their IDs were taken
    And a $all subscription whose lastSeen is <lastSeen> and whose lastPosition is <lastPosition>
    When the CronDispatcher runs
    Then it reads them with loadAllAfterPosition(<lastPosition>, batchSize)
    And it handles <which events>, in position order
    And an event whose ID is lower than lastSeen but whose position is higher is handled

    Examples:
      | lastSeen      | lastPosition          | which events                        |
      | an event's ID | that event's position | the events with a position above it |
      | null          | 0                     | the events from the first position  |

  @catch-up.ack-writes-position
  Scenario: ackSubscription writes the event's ID and its position
    Given a subscription with lastSeen null and lastPosition 0
    And an event E stored at position 7
    When ackSubscription is called with E's ID
    Then getSubscription returns lastSeen E's ID and lastPosition 7

  @catch-up.deleted-stream-no-stall
  Scenario: Deleting the stream of the cursor's last event does not stall the subscription
    Given a $all subscription whose lastSeen is the last event of stream S, at position 5
    And events of other streams at positions 6 and 7
    When deleteStream(S) is called
    And the CronDispatcher runs
    Then it reads the events with a position above 5, and handles those at positions 6 and 7
    And the cursor's lastPosition is 7

  @catch-up.legacy-cursor-resolved
  Scenario Outline: A cursor with lastSeen set and lastPosition 0 resolves its position once
    Given a subscription "orders" whose lastSeen is event E and whose lastPosition is 0, as written by an adapter that didn't keep positions
    And <E>
    When the CronDispatcher runs
    Then <outcome>

    Examples:
      | E                           | outcome                                                                                                                                               |
      | E is stored at position 4   | lastSeen is resolved to position 4 and stored as lastPosition, the events with a position above 4 are read, and a later run does not resolve it again |
      | E is no longer in the store | the read throws EVENT_LOAD_FAILED naming the subscription "orders", rather than returning nothing                                                     |

  @catch-up.has-more
  Scenario Outline: hasMore is true when a batch read was full
    Given <batchSize>
    And a subscription with <count> events after its cursor
    When catchUp is called for the subscription until it returns hasMore false
    Then the calls handle and return, in order: <calls>

    Examples:
      | batchSize          | count | calls                                                                        |
      | batchSize is 10    | 25    | 10 events, hasMore true; 10 events, hasMore true; 5 events, hasMore false    |
      | batchSize is 10    | 20    | 10 events, hasMore true; 10 events, hasMore true; 0 events, hasMore false    |
      | no batchSize given | 250   | 100 events, hasMore true; 100 events, hasMore true; 50 events, hasMore false |

  @catch-up.stream-subscription
  Scenario Outline: A subscription with a streamId reads that stream with loadStreamAfterPosition
    Given a subscription whose streamId is <streamId> and whose lastSeen is an event of that stream
    And events of that stream and of other streams appended after it
    When the CronDispatcher runs
    Then it reads them with loadStreamAfterPosition(<streamId>, lastPosition, batchSize)
    And it hands the handler only the events of <which> with a position above lastPosition, in position order

    Examples:
      | streamId              | which                          |
      | "BankAccount-acc-001" | the stream BankAccount-acc-001 |
      | "BankAccount"         | the category BankAccount       |

  @catch-up.advance-forward-only
  Scenario: advance never moves a cursor back
    Given a subscription whose lastSeen is an event at a later position
    When advance is called with an event at an earlier position
    Then the cursor stays at the later event

  @catch-up.subscription-manager
  Scenario: The SubscriptionManager creates, checks and resets cursors
    Given subscriptions "orders" and "billing" registered with the SubscriptionManager
    And only "orders" has a cursor in the subscriptions table, with 2 events after it
    When ensureAllSubscriptions is called
    Then it returns ["billing"]
    And a cursor for "billing" is created, with lastSeen null
    And the cursor of "orders" is unchanged
    When ensureAllSubscriptions is called again
    Then it returns [] and changes no cursor
    And isCaughtUp("orders") is false, since events remain after its cursor
    And areAllCaughtUp is false
    And getLagReport has an entry for "orders" and one for "billing"
    When both cursors are advanced to the last event
    Then isCaughtUp is true for each, and areAllCaughtUp is true
    When reset("orders") is called
    Then the cursor of "orders" is deleted and created again, with lastSeen null

  @catch-up.manager-cursors
  Scenario: register, get, list and delete keep and read cursors, list in name order
    Given an empty subscriptions table
    When "orders", "billing" and "audit" are registered and ensureAllSubscriptions is called
    Then get("billing") returns its cursor, with lastSeen null and lastPosition 0
    And get("unknown") returns null
    And list() returns the cursors of "audit", "billing" and "orders", in that order
    When delete("billing") is called
    Then get("billing") returns null
    And list() returns the cursors of "audit" and "orders"

  @catch-up.caught-up-own-stream
  Scenario Outline: isCaughtUp reads what the subscription reads
    Given a subscription whose streamId is <streamId>, whose cursor is at the last event of <its events>
    And events of other streams appended after it
    When isCaughtUp is called for it
    Then it returns true
    But once an event of <its events> is appended after the cursor, it returns false

    Examples:
      | streamId              | its events                     |
      | "BankAccount-acc-001" | the stream BankAccount-acc-001 |
      | "BankAccount"         | the category BankAccount       |

  @catch-up.lag-report
  Scenario: getLagReport lists each subscription's lag, in name order
    Given subscriptions "orders", a $all subscription with events after its cursor, and "billing", for stream "BankAccount-acc-001", caught up
    And the cursor of "orders" has failedEventId E and failedAttempts 2
    When getLagReport is called
    Then its subscriptions are "billing", then "orders"
    And each entry has name, streamId, lastSeen, lastPosition, caughtUp, failedEventId and failedAttempts
    And the entry of "billing" has streamId "BankAccount-acc-001" and caughtUp true
    And the entry of "orders" has streamId null, caughtUp false, failedEventId E and failedAttempts 2
    And allCaughtUp is false

  @catch-up.retryable-stops
  Scenario: A retryable error stops the subscription's pass at the event
    Given a subscription with events after its cursor
    And handling one of them throws a retryable error
    When the CronDispatcher runs
    Then the pass of that subscription stops at that event
    And the cursor stays on the event before it
    And the cursor's failedEventId is that event and its failedAttempts is 1
    And the next run handles that event again
    But another subscription in the same run, whose events all succeed, is read and advanced to its last event

  @catch-up.non-retryable-dead-lettered
  Scenario: A non-retryable error dead-letters the event
    Given a subscription with events after its cursor
    And handling one of them throws a non-retryable error
    When the CronDispatcher runs
    Then a dead letter is written for the event, with the handler's name and attempts 1
    And the cursor advances past it
    And the pass goes on with the next event

  @catch-up.failure-counted
  Scenario Outline: Runs that fail on one event are counted until it is dead-lettered
    Given maxDeliveries is 5
    And a subscription whose cursor has failedEventId E and failedAttempts <before>
    When the CronDispatcher runs and handling <event> <how it goes>
    Then <what happens>

    Examples:
      | before | event | how it goes                                             | what happens                                                                                                      |
      | 1      | E     | throws a retryable error                                | the pass stops at E, and failedAttempts is 2                                                                      |
      | 4      | E     | throws a retryable error                                | E is dead-lettered with attempts 5, the cursor advances past it, and failedEventId and failedAttempts are cleared |
      | 3      | E     | succeeds                                                | the cursor advances past E, and failedEventId and failedAttempts are cleared                                      |
      | 3      | E     | succeeds, and the next event F throws a retryable error | the cursor advances past E, the pass stops at F, and failedEventId is F with failedAttempts 1, not 4              |

  @catch-up.moves-past-dead-lettered-early
  Scenario: An early saga event past its window does not hold up the subscription
    Given a subscription whose next event is early for its saga
    And now - the event's occurredAt has reached the saga type's earlyEventWindow
    When the CronDispatcher runs
    Then the saga handler dead-letters the event with code SAGA_EVENT_EARLY and returns
    And the cursor moves past the event
    And the pass goes on with the next event

  @catch-up.backpressure-budgets
  Scenario Outline: The BackpressureController bounds a run
    Given a BackpressureController around the CronDispatcher, with batchSize 10 and <setting>
    And a subscription with 50 events after its cursor
    When the controller runs
    Then <outcome>

    Examples:
      | setting                                                   | outcome                                                                                                            |
      | no budgets given                                          | its maxDurationMs is 25000, its maxEventsPerRun 10000, its maxPassesPerSubscription 10 and its throttle delay 0 ms |
      | maxEventsPerRun 20 and maxPassesPerSubscription 5         | it handles 20 events and leaves the other 30 for the next run                                                      |
      | maxPassesPerSubscription 2                                | it reads 2 batches of the subscription, 20 events, and leaves the other 30 for the next run                        |
      | a maxDurationMs that has passed when the first batch ends | it reads no batch after the first and leaves the other 40 events for the next run                                  |
      | maxPassesPerSubscription 5 and a throttle delay of 100 ms | it waits at least 100 ms between two batches                                                                       |

  @catch-up.backpressure-report
  Scenario Outline: The BackpressureController's report says what ended the run
    Given a BackpressureController around the CronDispatcher, with batchSize 10 and <setting>
    And a subscription "orders" with <count> events after its cursor
    When the controller runs
    Then its BackpressureReport has eventsProcessed, durationMs, eventsPerSecond, stoppedBy and subscriptions
    And stoppedBy is <stoppedBy>
    And eventsProcessed is <events>
    And the entry of "orders" in subscriptions has eventsProcessed <events>, passes <passes> and hasMore <hasMore>
    And eventsPerSecond is eventsProcessed / (durationMs / 1000), or 0 when durationMs is 0

    Examples:
      | setting                                                   | count | stoppedBy | events | passes | hasMore |
      | no budgets given                                          | 25    | caught-up | 25     | 3      | false   |
      | maxEventsPerRun 20 and maxPassesPerSubscription 5         | 50    | events    | 20     | 2      | true    |
      | maxPassesPerSubscription 2                                | 50    | passes    | 20     | 2      | true    |
      | a maxDurationMs that has passed when the first batch ends | 50    | time      | 10     | 1      | true    |

  @catch-up.overlapping-runs
  Scenario: Two overlapping CronDispatcher runs stay correct through processed_events
    Given a subscription whose handler is a saga handler, with events after its cursor
    And two CronDispatcher runs that overlap, as when a stalled run's lease has expired and another holds it
    When both runs handle the same events of the subscription
    Then each event is finished on its saga once: the saga's version rises by one per event
    And a run that finds an event marked, whose mark the key rejects, or whose save conflicts and whose retry then finds the mark, treats the event as a repeat
    And the cursor ends at the last event, never moved back
