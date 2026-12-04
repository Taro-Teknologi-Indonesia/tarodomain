Feature: Event store
  The event store is the append-only log of all domain events (§3.1),
  reached through the EventStoreAdapter (§3.2) and the EventStore wrapper
  (§7.1). An append checks expectedVersion (§7.3, §16.1). Every event has
  a position in commit order, and global and catch-up reads go by position,
  not by event ID (§3.1, §18.1). The EventRegistry turns stored events back
  into typed ones, through upcasters for older versions (§3.4).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Appending and loading a stream (§3.2, §7.1) ---------------------------

  @event-store.append-and-load-stream
  Scenario: Appended events load back in version order with every envelope field
    Given events appended to a stream
    When the stream is loaded with loadStream
    Then the events come back in version order
    And each has its id, eventName, eventVersion, correlationId, causationId, metadata, occurredAt and business fields
    And loadStream from version n returns only the events after version n, from n + 1 on
    And loadStream with no version returns the whole stream

  @event-store.append-result
  Scenario: appendToStream returns the stream ID, the stream's new version and the appended events
    Given a stream S at version 2
    When events E1, E2 and E3 are appended to S with expectedVersion 2
    Then appendToStream returns an AppendResult whose streamId is S and whose version is 5
    And its events are 3 EventRefs, in append order: E1's, E2's and E3's
    And each EventRef holds its event's id as eventId, its eventName as eventType, S as streamId, and its version in S as version: 3, 4 and 5

  @event-store.append-atomic
  Scenario: An append of several events where one can't be written keeps none of them
    Given a store whose appends are all-or-nothing, as D1's batch and InMemory are, not a DynamoDB append split into several transactions
    And a stream S at version 2
    And a stored event X in another stream
    When events E1, E2 and E3 are appended to S with expectedVersion 2, E3 with X's id as its id
    Then the append fails: E3 can't be written, since its event_id, the primary key, is taken
    And neither E1 nor E2 is stored
    And getStreamVersion returns 2 for S

  @event-store.stream-id-convention
  Scenario: An aggregate's stream ID is its type and its UUID
    Given a BankAccount aggregate with id "0190a5b2-7c3e-7000-8000-0000000000aa" and uncommitted events
    When the EventSourcedRepository saves it
    Then the events are appended to the stream "BankAccount-0190a5b2-7c3e-7000-8000-0000000000aa"

  @event-store.stream-queries
  Scenario: streamExists, getStreamVersion and getStreamMetadata answer for a stream, and deleteStream removes it
    Given a stream S with 3 events, and a stream ID T with no events
    Then streamExists returns true for S and false for T
    And getStreamVersion returns 3 for S and 0 for T
    And getStreamMetadata returns metadata for S and null for T
    When deleteStream is called for S
    Then streamExists returns false for S
    And loadStream for S returns no events

  # --- Optimistic concurrency (§7.3, §16.1) ----------------------------------

  @event-store.stale-append-conflicts
  Scenario Outline: An append whose expectedVersion isn't the stream's version conflicts
    Given a stream at version 2
    When events are appended with expectedVersion <expectedVersion>
    Then the append throws OPTIMISTIC_CONCURRENCY, category concurrency, retryable
    And nothing is appended to the stream

    Examples:
      | expectedVersion        |
      | 1, behind the stream   |
      | 3, ahead of the stream |

  @event-store.new-stream-race-conflicts
  Scenario: Of two appends that create one stream, only one commits
    Given a stream that doesn't exist
    When two appends to it both use expectedVersion 0
    Then one commits
    And the other throws OPTIMISTIC_CONCURRENCY

  # --- Positions (§3.1) ------------------------------------------------------

  @event-store.positions-follow-versions
  Scenario: Positions agree with versions within a stream
    Given a stream with events at versions n and n + 1
    When they are loaded
    Then version n + 1 has a higher position than version n

  @event-store.load-all-by-position
  Scenario: loadAll reads after an event's position, not after its ID
    Given an event A whose ID sorts before event B's but whose append commits after B's
    When loadAll is called with fromEventId = B
    Then it returns A, and every event whose position is after B's, in position order
    And it does not return an event whose position is before B's, even when its ID sorts after B's

  @event-store.unpositioned-not-read
  Scenario: An event without a position yet is not read
    Given a store that gives positions with a Sequencer
    And an event that has committed but has no position yet
    When loadAll and loadStreamAfterEvent are called
    Then neither returns the event
    And it is returned once it has a position

  @event-store.load-stream-after-event
  Scenario: loadStreamAfterEvent reads a stream or category after an event's position
    Given events in a per-aggregate stream and in its category
    When loadStreamAfterEvent is called with a streamId and an afterEventId
    Then it returns that stream's or category's events whose position is after the given event's
    And in position order

  @event-store.unknown-cursor-event
  Scenario Outline: A read after an event that isn't in the store throws EVENT_LOAD_FAILED
    Given a store whose only stream holds 3 events, E1 to E3
    And an event ID X that is not in the store
    When <read> is called with X as its <argument>
    Then it throws EVENT_LOAD_FAILED, with X in its context
    And it doesn't return the stream from its start

    Examples:
      | read                                | argument     |
      | loadAll                             | fromEventId  |
      | loadStreamAfterEvent for the stream | afterEventId |

  @event-store.load-after-position
  Scenario Outline: loadAllAfterPosition and loadStreamAfterPosition read the events after a position, in position order
    Given events E1 to E3 in stream S and F1 in stream T, appended in the order E1, F1, E2, E3
    And p is E1's position
    When <read> is called with p
    Then it returns <events>, in position order

    Examples:
      | read                          | events        |
      | loadAllAfterPosition          | F1, E2 and E3 |
      | loadStreamAfterPosition for S | E2 and E3     |

  @event-store.no-cursor-reads-from-start
  Scenario Outline: A read with no cursor starts at the first position
    Given a store whose only stream holds 3 events, E1 to E3
    When <read> is called with no cursor
    Then it returns E1, E2 and E3, in position order

    Examples:
      | read                                |
      | loadAll                             |
      | loadStreamAfterEvent for the stream |

  @event-store.max-count
  Scenario Outline: maxCount limits a read to the first events it would return
    Given a store whose only stream holds 5 events, E1 to E5
    When <read> is called with maxCount 2
    Then it returns <events>

    Examples:
      | read                                          | events    |
      | loadStream for the stream from version 1      | E2 and E3 |
      | loadAll from E1                               | E2 and E3 |
      | loadStreamAfterEvent for the stream, after E1 | E2 and E3 |
      | loadAllAfterPosition from E1's position       | E2 and E3 |
      | loadStreamAfterPosition for the stream, from E1's position | E2 and E3 |

  # --- Other reads (§3.2, §28.3) ---------------------------------------------

  @event-store.load-by-correlation-id
  Scenario: loadByCorrelationId returns every event of one correlation ID
    Given events in several streams sharing one correlationId
    And events with another correlationId
    When loadByCorrelationId is called with the first correlationId
    Then it returns every event with that correlationId, and no other

  @event-store.load-by-ids
  Scenario: loadByIds returns the events in the order given, leaving out IDs not in the store
    Given stored events A, B and C
    And an event ID X that is not in the store
    When loadByIds is called with C, X, A, B
    Then it returns C, A, B in that order
    And it doesn't throw for X

  # --- The EventRegistry and upcasters (§3.3, §3.4) --------------------------

  @event-store.upcasters-chain
  Scenario: Upcasters run in a chain on read, before the event is deserialized
    Given the event type "Deposited" registered at version "1.2.0"
    And an upcaster A from "1.0.0" to "1.1.0" and an upcaster B from "1.1.0" to "1.2.0"
    And a "Deposited" event stored at version "1.0.0"
    When the stream is loaded through the EventStore
    Then A runs on the stored data, then B on A's result
    And the factory is called with B's result
    And the event loaded has eventVersion "1.2.0"
    And the stored event is still at version "1.0.0"

  @event-store.registry-knows
  Scenario Outline: EventRegistry.knows tells a registered event type and version from one that isn't
    Given an EventRegistry with "Deposited" registered at version "1.2.0" and at no other version
    And upcasters for "Deposited" from "1.0.0" to "1.1.0" and from "1.1.0" to "1.2.0"
    And an upcaster for "Deposited" from "0.8.0" to "0.9.0", a version that isn't registered
    When knows is called with <arguments>
    Then it returns <answer>

    Examples:
      | arguments              | answer                                                   |
      | ("Deposited")          | true, since a version of the type is registered          |
      | ("Deposited", "1.2.0") | true, since that version is registered                   |
      | ("Deposited", "1.0.0") | true, since upcasters lead from it to "1.2.0"            |
      | ("Deposited", "1.1.0") | true, since an upcaster leads from it to "1.2.0"         |
      | ("Deposited", "0.8.0") | false, since its upcaster leads to no registered version |
      | ("Deposited", "2.0.0") | false                                                    |
      | ("Withdrawn")          | false                                                    |
      | ("Withdrawn", "1.0.0") | false                                                    |

  @event-store.registry-deserialize-errors
  Scenario Outline: EventRegistry.deserialize rejects an unknown type, and a version it can't reach
    Given an EventRegistry with "Deposited" registered at version "1.2.0" and at no other version
    And upcasters for "Deposited" from "1.0.0" to "1.1.0" and from "1.1.0" to "1.2.0"
    And an upcaster for "Deposited" from "0.8.0" to "0.9.0", a version that isn't registered
    When deserialize is called with a SerializedEvent whose event_type is "<type>" and event_version "<version>"
    Then <result>

    Examples:
      | type      | version | result                                                 |
      | Withdrawn | 1.0.0   | it throws UNKNOWN_EVENT_TYPE                           |
      | Deposited | 2.0.0   | it throws EVENT_VERSION_MISMATCH                       |
      | Deposited | 0.8.0   | it throws EVENT_VERSION_MISMATCH                       |
      | Deposited | 1.0.0   | it returns a Deposited event with eventVersion "1.2.0" |

  # --- Subscription cursors (§3.2, §18.1) ------------------------------------

  @event-store.subscriptions
  Scenario: A subscription keeps a cursor whose lastSeen is an event ID
    When a subscription is created with subscribe
    Then getSubscription returns it with lastSeen null
    And listSubscriptions lists it
    When ackSubscription is called with an event's ID
    Then getSubscription returns that event ID as lastSeen
    When deleteSubscription is called
    Then getSubscription returns null
