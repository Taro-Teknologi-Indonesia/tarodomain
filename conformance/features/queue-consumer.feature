Feature: Queue consumer
  In eventual mode a separate worker consumes the queue (§10.5): it
  deserializes each message's event, publishes it to its own
  InMemoryEventBus and acks the message. On failure it retries the message
  or, for an error that isn't retryable, dead-letters it and acks it
  (§21.2).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @queue-consumer.retry-or-dead-letter
  Scenario Outline: A failed message is retried or dead-lettered
    Given a queue message whose event a handler fails on with a <kind> error
    When the queue consumer handles the message
    Then <what happens>

    Examples:
      | kind          | what happens                                                                                |
      | retryable     | the message is not acked and is left for the queue to deliver again                         |
      | non-retryable | a dead letter is written with the handler's name and the event ID, and the message is acked |
