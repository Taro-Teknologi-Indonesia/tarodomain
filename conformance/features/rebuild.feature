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

  @rebuild.batch-size-default
  Scenario: Without a batchSize the rebuild reads batches of the CronDispatcher's default, 100
    Given the projection "BalanceProjection" with 250 events to replay, which it handles without error
    When rebuild is called for it with no batchSize
    Then each catchUp reads at most 100 events
    And catchUp is called 3 times
    And rebuild returns a RebuildResult with eventsProcessed 250, passes 3 and completed true

  @rebuild.rebuild-all
  Scenario Outline: rebuildAll rebuilds each projection in order, with the same options
    Given the projections P1, P2 and P3, each with events to replay
    And P2's handler <P2 handles>, and P1 and P3 handle every event
    When rebuildAll is called with P1, P2 and P3 and <options>
    Then each projection rebuilt is rebuilt with <options>, one at a time: a rebuild starts after the one before it returns
    And the RebuildAllResult's results are <results>
    And its completed is <completed>

    Examples:
      | P2 handles                            | options                               | results                                                                               | completed |
      | every event                           | batchSize 10                          | P1's, P2's and P3's, in that order, each completed true                               | true      |
      | throws a retryable error on one event | batchSize 10                          | P1's, completed true, then P2's, completed false; P3 is not rebuilt and has no result | false     |
      | throws a retryable error on one event | batchSize 10 and continueOnError true | P1's, P2's and P3's, in that order, each completed true                               | true      |

  @rebuild.rebuild-shards
  Scenario: rebuildShards is rebuildAll over a shard manager's projections, in shard order
    Given a shard manager whose projections are the shards S0, S1 and S2, in that shard order
    When rebuildShards is called with it and batchSize 10
    Then it rebuilds S0, then S1, then S2, as rebuildAll with S0, S1 and S2 and batchSize 10 does
    And it returns a RebuildAllResult whose results are S0's, S1's and S2's, in that order

  # --- SagaRebuilder (§20.2) -------------------------------------------------

  @rebuild.saga-instance-result
  Scenario Outline: rebuildInstance returns the saga's status after the replay
    Given a stored "TransferSaga" with sagaId S
    And eventStore.loadByCorrelationId(S) returns <events>
    When SagaRebuilder.rebuildInstance runs for TransferSaga and S
    Then it returns a SagaRebuildResult with sagaType "TransferSaga", sagaId S, eventsReplayed <replayed> and status <status>
    And <stored>

    Examples:
      | events                                                                      | replayed | status    | stored                                          |
      | TransferStarted, MoneyWithdrawn and MoneyDeposited, which complete the saga | 3        | COMPLETED | the saga is stored again, COMPLETED             |
      | no events, so nothing starts a saga                                         | 0        | null      | the saga stays deleted: load for S returns null |

  @rebuild.saga-marks-instance-only
  Scenario: Rebuilding a saga clears only that instance's marks
    Given two "TransferSaga" sagas S1 and S2, each with marks in processed_events
    When SagaRebuilder.rebuildInstance runs for TransferSaga and S1
    Then processedEvents.deleteByHandler is called with "TransferSaga" and S1
    And S2's marks are all still in processed_events

  @rebuild.saga-type-and-all
  Scenario: rebuildType rebuilds every stored saga of a type, and rebuildAll each type in order
    Given 3 stored "TransferSaga" sagas, one RUNNING, one COMPLETED and one FAILED, and 2 stored "OrderSaga" sagas
    When SagaRebuilder.rebuildType runs for TransferSaga
    Then it collects the IDs of the 3 TransferSagas with loadByStatus for each status, with sagaType "TransferSaga", page by page
    And it runs rebuildInstance for each of them, one at a time, in the order collected
    And it returns a SagaRebuildAllResult with sagaType "TransferSaga" and their 3 SagaRebuildResults, in that order
    And no OrderSaga is rebuilt
    When SagaRebuilder.rebuildAll runs with OrderSaga and TransferSaga
    Then it runs rebuildType for OrderSaga, then for TransferSaga
    And it returns their 2 SagaRebuildAllResults, OrderSaga's first
