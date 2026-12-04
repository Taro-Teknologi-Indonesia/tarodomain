Feature: Event bus
  An EventBus publishes events to their handlers (§10.1, §10.2). The
  InMemoryEventBus (§10.4) calls its subscribed handlers synchronously and
  stops at the first failure, unless the caller asks for results. The
  CloudflareQueueEventBus (§10.3) sends the events to a queue in batches.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- InMemoryEventBus (§10.4) ----------------------------------------------

  @event-bus.publish-all-fail-fast
  Scenario: publishAll stops at the first handler failure and throws EventHandlerError
    Given an InMemoryEventBus with one handler subscribed, which throws on event E1
    When publishAll is called with E1 and E2
    Then it throws EventHandlerError
    And the handler is not called with E2

  @event-bus.subscribe-once-by-name
  Scenario: A handler is subscribed once by its name, and unsubscribe removes it
    Given an InMemoryEventBus with a handler H1 named "audit" subscribed
    When the same handler is subscribed again
    And another handler H2, also named "audit", is subscribed
    Then neither subscribe throws
    When an event is published
    Then H1 is called once
    And H2 is not called
    When H1 is unsubscribed
    And an event is published
    Then H1 is not called

  @event-bus.publish-all-with-results
  Scenario: publishAllWithResults goes on after a failure and doesn't throw
    Given an InMemoryEventBus with handlers "audit", which throws on every event, and "ledger"
    When publishAllWithResults is called with E1 and E2
    Then it doesn't throw
    And "audit" and "ledger" are each called with E1 and E2
    And the results it returns include audit's failures and ledger's successes

  # --- CloudflareQueueEventBus (§10.3) ---------------------------------------

  @event-bus.queue-send-batch-chunked
  Scenario: The CloudflareQueueEventBus sends the events with sendBatch, at most 100 per call
    Given a CloudflareQueueEventBus on a queue
    When publishAll is called with 250 events
    Then queue.sendBatch is called 3 times, with 100, 100 and 50 messages
    And each event is sent once, its message body its SerializedEvent
