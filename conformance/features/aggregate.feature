Feature: Aggregate
  An AggregateRoot (§5.1) applies each event it raises or replays through
  its on<EventName> method, and counts it in its version (§5.2). Raised
  events wait in an uncommitted buffer until they are marked committed;
  replayed ones don't. toSnapshot and restoreSnapshot carry its state to
  and from a snapshot (§5.4).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Version and uncommitted events (§5.1, §5.2) ---------------------------

  @aggregate.version-and-uncommitted
  Scenario: Raised events count in the version and wait uncommitted until marked committed
    Given an aggregate loaded from 2 events of history
    When it raises 3 events
    Then its version is 5 and its committedVersion 2
    And hasUncommittedChanges is true
    And getUncommittedChanges returns the 3 events in the order raised
    And a change to the list it returned doesn't change the aggregate's uncommitted events
    When markChangesAsCommitted is called
    Then getUncommittedChanges returns an empty list
    And hasUncommittedChanges is false
    And its version and committedVersion are 5

  @aggregate.load-from-history
  Scenario Outline: loadFromHistory replays events without queuing them
    Given a new aggregate
    When loadFromHistory is called with 3 events and <snapshotVersion>
    Then each event's on<EventName> method is called, in order
    And the version is <version>
    And getUncommittedChanges returns an empty list

    Examples:
      | snapshotVersion    | version                                       |
      | no snapshotVersion | 3                                             |
      | snapshotVersion 5  | 8: set to 5 first, then 1 more for each event |

  @aggregate.throwing-handler-changes-nothing
  Scenario: An event whose handler throws changes nothing
    Given an aggregate at version 2 with no uncommitted events
    When it raises an event whose on<EventName> method throws an error E
    Then raise throws E itself, unchanged, to its caller
    And the version is still 2
    And getUncommittedChanges returns an empty list

  @aggregate.unknown-event
  Scenario Outline: An event with no on<EventName> method goes to onUnknownEvent
    Given a new aggregate whose class has no onFeeCharged method and <override>
    When loadFromHistory is called with a FeeCharged event
    Then <result>

    Examples:
      | override                                     | result                                                         |
      | doesn't override onUnknownEvent              | it throws MissingEventHandlerError, and the version is still 0 |
      | overrides onUnknownEvent to accept the event | onUnknownEvent is called with the event, and the version is 1  |

  # --- Snapshots (§5.4) ------------------------------------------------------

  @aggregate.to-snapshot
  Scenario: toSnapshot takes the public fields, the private state under "#private", and the version
    Given an aggregate at version 4 with public fields balance = 100, openedAt, the date 2026-01-01T00:00:00.000Z, and limit, a value object whose value is 500
    And a toSnapshotState that returns { pin: "1234" }
    When toSnapshot is called
    Then it returns version 4
    And data is { balance: 100, openedAt: "2026-01-01T00:00:00.000Z", limit: 500, "#private": { pin: "1234" } }
    And data holds no id, version or uncommitted events

  @aggregate.restore-snapshot
  Scenario: restoreSnapshot assigns the public fields, never the id, and sets the version
    Given an aggregate with id A and one uncommitted event
    When restoreSnapshot is called with version 4 and data { balance: 100, id: "B", "#private": { pin: "1234" } }
    Then its balance is 100
    And its id is still A
    And it has no field named "#private"
    And restoreSnapshotState is called with { pin: "1234" }
    And its version and committedVersion are 4
    And getUncommittedChanges returns an empty list

  @aggregate.snapshot-round-trip
  Scenario: An aggregate restored from its own snapshot equals it, with its version and no uncommitted events
    Given an aggregate A loaded from 3 events of history that raises 1 more event, with public fields balance = 100 and owner = "ana"
    And a toSnapshotState that returns { pin: "1234" } and a restoreSnapshotState that sets the pin from it
    When A.markChangesAsCommitted is called and A.toSnapshot returns { data, version }
    And a new aggregate B with A's id has restoreSnapshot called with data and version
    Then B's balance is 100, its owner "ana" and its pin "1234", as A's are
    And B's version and committedVersion are 4
    And B's getUncommittedChanges returns an empty list
