Feature: Projection
  A Projection (§12.1) updates a read model from events. handle(event) skips
  an event that processedEvents has marked for the projection's instance,
  calls the on<EventName> method the event's name selects (§12.2), and then
  marks the event (§12.3, §14.2). An event with no such method is skipped
  and marked. A ShardProjection gives each shard its own instance.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @projection.handle-marks-once
  Scenario Outline: A projection handles an unmarked event once, then marks it
    Given a projection named "balances" whose onMoneyDeposited method <behaviour>
    And a MoneyDeposited event E that processedEvents <marked> for handler "balances", instance "balances"
    When handle(E) is called
    Then processedEvents.exists("balances", "balances", E.id) is checked first
    And <outcome>

    Examples:
      | behaviour | marked         | outcome                                                                                            |
      | returns   | has not marked | onMoneyDeposited is called once with E, then markProcessed("balances", "balances", E.id) is called |
      | returns   | has marked     | onMoneyDeposited is not called and nothing is marked again                                         |
      | throws    | has not marked | the error goes up and E is not marked, so a later handle(E) calls onMoneyDeposited again           |

  @projection.unknown-event-marked
  Scenario: An event with no on<EventName> method is skipped and marked
    Given a projection named "balances" that has no onAccountClosed method
    When handle is called with an AccountClosed event E
    Then no method of the projection is called and no error is thrown
    And E is marked with markProcessed("balances", "balances", E.id), so it is not retried

  @projection.shard-instance
  Scenario: A shard handles only its share of the events, under its own instance
    Given a ShardProjection "balances" with shardCount 2, whose getInstanceId gives each shard its own name
    And an event E whose hash(shardKey) % 2 is 1
    When E is handled by shard 0 and by shard 1
    Then only shard 1 calls its on<EventName> method for E
    And shard 1 marks E with handler_name "balances" and handler_instance shard 1's name
    And shard 0 neither handles E nor marks it: processed_events has no row for E with handler_instance shard 0's name
    But a projection "totals" that is not sharded marks its events with handler_instance "totals"
