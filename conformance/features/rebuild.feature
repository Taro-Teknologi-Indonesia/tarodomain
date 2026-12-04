Feature: Rebuild
  The ProjectionRebuilder (§20.1) rebuilds a projection's read model from
  the event store: it resets the projection's subscription (§18.2), clears
  its idempotency records (§12.3) and replays every event through catch-up,
  between the projection's onRebuildStart and onRebuildComplete hooks.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @rebuild.projection-flow
  Scenario Outline: rebuild resets, clears and replays a projection, in order
    Given the projection "BalanceProjection", whose subscription has a lastSeen and which has marks in processed_events
    And 3 batches of events to replay, so catchUp answers hasMore true twice, then false
    When rebuild is called for it with <options>
    Then the calls are, in order: <calls>
    And the subscription "BalanceProjection" was reset with lastSeen null before the first catchUp

    Examples:
      | options                | calls                                                                                           |
      | no options             | onRebuildStart, reset, deleteByHandler("BalanceProjection"), catchUp 3 times, onRebuildComplete |
      | callHooks false        | reset, deleteByHandler("BalanceProjection"), catchUp 3 times                                    |
      | resetIdempotency false | onRebuildStart, reset, catchUp 3 times, onRebuildComplete                                       |
