Feature: Rebuild
  The ProjectionRebuilder (§20.1) rebuilds a projection's read model from
  the event store: it resets the projection's subscription (§18.2), clears
  its idempotency records (§12.3) and replays every event through catch-up,
  between the projection's onRebuildStart and onRebuildComplete hooks. An
  event the projection fails on stops the rebuild, or with continueOnError
  is dead-lettered at once (§21.1), and the RebuildResult says which.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @rebuild.projection-flow
  Scenario Outline: rebuild resets, clears and replays a projection, in order
    Given the projection "BalanceProjection", whose subscription has a lastSeen and which has marks in processed_events
    And 115 events to replay, which the projection handles without error
    When rebuild is called for it with batchSize 10 and <options>
    Then the calls are, in order: <calls>
    And the subscription "BalanceProjection" was reset with lastSeen null before the first catchUp
    And rebuild returns a RebuildResult with projection "BalanceProjection", eventsProcessed 115, passes 12, completed true, and no failedEventId or error

    Examples:
      | options                                  | calls                                                                                            |
      | no other options                         | onRebuildStart, reset, deleteByHandler("BalanceProjection"), catchUp 12 times, onRebuildComplete |
      | callHooks true and resetIdempotency true | onRebuildStart, reset, deleteByHandler("BalanceProjection"), catchUp 12 times, onRebuildComplete |
      | callHooks false                          | reset, deleteByHandler("BalanceProjection"), catchUp 12 times                                    |
      | resetIdempotency false                   | onRebuildStart, reset, catchUp 12 times, onRebuildComplete                                       |

  @rebuild.max-passes
  Scenario: Reaching maxPasses stops the rebuild before it completes
    Given the projection "BalanceProjection" with 115 events to replay, which it handles without error
    When rebuild is called for it with batchSize 10 and maxPasses 5
    Then catchUp is called 5 times
    And onRebuildComplete is not called
    And rebuild returns a RebuildResult with eventsProcessed 50, passes 5 and completed false

  @rebuild.continue-on-error
  Scenario Outline: An event the projection fails on stops the rebuild, or is dead-lettered at once
    Given the projection "BalanceProjection" with 5 events to replay, E1 to E5
    And its handler throws a retryable error R on E3, and handles the others
    When rebuild is called for it with <option>
    Then <handled>
    And <where E3 is>
    And <hook>
    And rebuild returns a RebuildResult with <result>

    Examples:
      | option                | handled                                     | where E3 is                                                                        | hook                            | result                                             |
      | no continueOnError    | E1 and E2 are handled, and E4 and E5 aren't | the cursor is left at E2, before E3, and E3 is not dead-lettered                   | onRebuildComplete is not called | completed false, failedEventId E3's id and error R |
      | continueOnError false | E1 and E2 are handled, and E4 and E5 aren't | the cursor is left at E2, before E3, and E3 is not dead-lettered                   | onRebuildComplete is not called | completed false, failedEventId E3's id and error R |
      | continueOnError true  | E1, E2, E4 and E5 are handled               | E3 is dead-lettered for "BalanceProjection" on its first failure, though retryable | onRebuildComplete is called     | completed true, eventsProcessed 4                  |
