Feature: Event store
  The event store is the append-only log of all domain events (§3.1),
  reached through the EventStoreAdapter (§3.2) and the EventStore wrapper
  (§7.1). An append checks expectedVersion (§7.3, §16.1). Every event has
  a position in commit order, and global and catch-up reads go by position,
  not by event ID (§3.1, §18.1).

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
    And loadStream from a given version returns only the events from that version on

  # --- Optimistic concurrency (§7.3, §16.1) ----------------------------------

  @event-store.stale-append-conflicts
  Scenario: An append with a stale expectedVersion conflicts
    Given a stream at version 2
    When events are appended with expectedVersion 1
    Then the append throws OPTIMISTIC_CONCURRENCY, category concurrency, retryable
    And nothing is appended to the stream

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

  # --- Other reads (§3.2, §28.3) ---------------------------------------------

  @event-store.load-by-correlation-id
  Scenario: loadByCorrelationId returns every event of one correlation ID
    Given events in several streams sharing one correlationId
    And events with another correlationId
    When loadByCorrelationId is called with the first correlationId
    Then it returns every event with that correlationId, and no other

  @event-store.load-by-ids
  Scenario: loadByIds returns the events in the order given
    Given stored events A, B and C
    When loadByIds is called with C, A, B
    Then it returns C, A, B in that order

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
