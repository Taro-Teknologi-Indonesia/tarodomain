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

  @queue-consumer.retry-delay-default
  Scenario Outline: The consumer retries with its retryDelaySeconds, 30 by default
    Given a queue consumer <built>
    And a queue message whose event a handler fails on with a retryable error, on attempt 1
    When the queue consumer handles the message
    Then message.retry is called with delaySeconds <delay>

    Examples:
      | built                           | delay |
      | built without retryDelaySeconds | 30    |
      | built with retryDelaySeconds 60 | 60    |

  @queue-consumer.undeserializable-message
  Scenario Outline: A message whose body doesn't deserialize goes to the DeadLetterWriter as the consumer's failure
    Given maxDeliveries is 5
    And an EventRegistry with "Deposited" registered at version "1.2.0" and at no other version, and no upcasters
    And a queue message, on attempt <attempts>, whose body is <body>
    When the queue consumer handles the message
    Then EventRegistry.deserialize throws <error>
    And no handler is called
    And the DeadLetterWriter decides with handlerName "$consumer", the event ID <eventId>, the event type <eventType>, the raw body as payload, and deliveries <attempts>
    And a dead letter is written with handlerName "$consumer", that event ID and type, the raw body as payload, the error's code and attempts <attempts>
    And the message is acked, not retried

    Examples:
      | body                                                                                                                     | attempts | error                                                                         | eventId                                | eventType   |
      | a SerializedEvent with event_id "0190a5b2-7c3e-7000-8000-000000000e01" and event_type "Withdrawn"                        | 1        | UNKNOWN_EVENT_TYPE, a non-retryable error, so it is dead-lettered at once     | "0190a5b2-7c3e-7000-8000-000000000e01" | "Withdrawn" |
      | a SerializedEvent with event_id "0190a5b2-7c3e-7000-8000-000000000e02", event_type "Deposited" and event_version "2.0.0" | 1        | EVENT_VERSION_MISMATCH, a non-retryable error, so it is dead-lettered at once | "0190a5b2-7c3e-7000-8000-000000000e02" | "Deposited" |
      | { "event_id": "not-a-uuid" }, with no event_type                                                                         | 1        | UNKNOWN_EVENT_TYPE, a non-retryable error, so it is dead-lettered at once     | a fresh UUIDv7                         | ''          |
      | [1, 2], not a JSON object                                                                                                | 5        | SERIALIZATION_ERROR, retryable, so it is dead-lettered on the 5th delivery    | a fresh UUIDv7                         | ''          |
