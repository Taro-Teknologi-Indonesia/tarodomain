Feature: Wake-up bus
  An eventual-mode event bus that carries event IDs, not events (§24.4.3).
  After the unit of work commits it sends a WakeUp to a FIFO queue for each
  correlation ID among the committed events. A worker loads the events from the event store by ID and
  dispatches them as the queue consumer does.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @wake-up-bus.one-message-per-correlation
  Scenario: One WakeUp is sent per correlation ID after the commit
    Given a command whose unit of work appends events with two correlation IDs
    When the unit of work commits
    Then nothing is sent before the commit
    And one WakeUp is sent for each correlation ID
    And each WakeUp's eventIds are the IDs of that correlation ID's committed events, in append order
    And its message group is the correlationId
    And its deduplication ID is the first event ID

  @wake-up-bus.nothing-on-rollback
  Scenario: A rolled-back unit of work sends no WakeUp
    Given a command whose unit of work appends events
    When the unit of work rolls back
    Then no WakeUp is sent
    And none of its events can be loaded from the event store

  @wake-up-bus.worker-loads-by-id
  Scenario Outline: The worker loads a WakeUp's events by ID
    Given a WakeUp holding committed event IDs
    And handling its events <how it goes>
    When the worker receives the message
    Then it loads the events from the event store by ID with loadByIds
    And it dispatches them to its InMemoryEventBus
    And <what happens to the message>

    Examples:
      | how it goes                                                              | what happens to the message                                     |
      | succeeds                                                                 | it deletes the message                                          |
      | throws a retryable error, with ApproximateReceiveCount 1                 | it leaves the message, for the queue to deliver again           |
      | throws a non-retryable error                                             | it writes a dead letter for the event and deletes the message   |
      | throws a retryable error, with ApproximateReceiveCount 5 = maxDeliveries | it writes a dead letter with attempts 5 and deletes the message |
