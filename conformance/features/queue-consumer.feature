Feature: Queue consumer
  In eventual mode a separate worker consumes the queue (§10.5): it
  deserializes each message's event, publishes it to its own
  InMemoryEventBus and acks the message. On a failure the DeadLetterWriter
  decides (§21.2), from the error and message.attempts: the consumer either
  calls message.retry with its retryDelaySeconds, or dead-letters the event
  and acks the message. It never leaves a message neither acked nor
  retried: on Cloudflare Queues that counts as delivered, and the event
  would be lost.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @queue-consumer.retry-or-dead-letter
  Scenario Outline: A message is acked, retried or dead-lettered
    Given maxDeliveries is 5 and retryDelaySeconds is 30
    And a queue message whose event a handler <how it goes>, on attempt <attempts>
    When the queue consumer handles the message
    Then <what happens>

    Examples:
      | how it goes                         | attempts | what happens                                                                                                |
      | handles                             | 1        | the message is acked                                                                                        |
      | fails on with a retryable error     | 1        | message.retry is called with delaySeconds 30, and the message is not acked                                  |
      | fails on with a retryable error     | 4        | message.retry is called with delaySeconds 30, and the message is not acked                                  |
      | fails on with a retryable error     | 5        | a dead letter is written with the handler's name, the event ID and attempts 5, and the message is acked     |
      | fails on with a non-retryable error | 1        | a dead letter is written with the handler's name, the event ID and attempts 1, and the message is acked     |
      | fails on with SAGA_EVENT_EARLY      | 5        | message.retry is called with delaySeconds 30, and no dead letter is written: the early-event window decides |
