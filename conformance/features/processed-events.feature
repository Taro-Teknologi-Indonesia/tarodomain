Feature: Processed events
  The ProcessedEventStore (§12.3) marks an event as handled by one handler
  instance, keyed by (handler_name, handler_instance, event_id): a projection
  and its shard, or a saga type and its sagaId. markProcessed is idempotent.
  A rebuild clears a handler's marks with deleteByHandler (§20.1).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @processed-events.mark-idempotent
  Scenario: Marking the same event twice keeps one mark
    Given a handler name, a handler instance and an event ID
    When markProcessed is called for them twice
    Then exists returns true for them
    And count for the handler instance is 1

  @processed-events.delete-by-handler
  Scenario Outline: deleteByHandler removes one handler's marks and returns the count
    Given handler "orders" has 2 marks for instance "a" and 1 for instance "b"
    And handler "billing" has 1 mark
    When deleteByHandler is called with <arguments>
    Then it returns <count>
    And <removed> are removed
    And every other mark remains

    Examples:
      | arguments     | count | removed                         |
      | "orders"      | 3     | all of handler "orders"'s marks |
      | "orders", "a" | 2     | instance "a"'s marks            |
