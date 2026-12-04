Feature: Repository
  The EventSourcedRepository (§6.2) loads an aggregate from its latest
  snapshot and the events after it, and saves its uncommitted events, then
  a snapshot every snapshotEvery versions. Snapshots are non-critical: the
  repository works without them. A StateRepository (§6.3) keeps an
  aggregate's state in its own table instead, and still publishes its
  events (§15.4).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Loading (§4.1, §6.2) --------------------------------------------------

  @repository.load-from-snapshot
  Scenario Outline: load restores the latest snapshot and replays only the events after it
    Given an aggregate whose latest snapshot is at version 5 and whose stream holds <events>
    When the repository loads it
    Then restoreSnapshot is called with the snapshot's data and version 5
    And loadFromHistory is called with <replayed>
    And the aggregate's version is <version>, with no uncommitted events

    Examples:
      | events   | replayed                       | version |
      | 7 events | the events at versions 6 and 7 | 7       |
      | 5 events | no events                      | 5       |

  @repository.not-found
  Scenario: load throws AggregateNotFoundError only when there is no snapshot and no event
    Given an aggregate ID with no snapshot and no events
    When the repository loads it
    Then it throws AggregateNotFoundError

  @repository.load-or-null
  Scenario: loadOrNull returns null for an aggregate that doesn't exist
    Given a command handler, and an aggregate ID with no snapshot and no events
    When the handler calls loadOrNull with that ID
    Then it returns null
    And loadOrNull with the ID of an aggregate that has events returns the aggregate

  @repository.exists
  Scenario: exists is true for an aggregate with events or a snapshot, and false for an ID with neither
    Given an aggregate A whose stream holds 2 events
    And an aggregate C with a stored snapshot and no events in its stream
    And an aggregate ID B with no snapshot and no events
    Then the repository's exists returns true for A's id and for C's
    And it returns false for B
    And neither call throws

  # --- Saving (§6.2) ---------------------------------------------------------

  @repository.save-without-changes
  Scenario: Saving an aggregate with no uncommitted events writes and publishes nothing
    Given a loaded aggregate with no uncommitted events
    When the repository saves it
    Then nothing is appended to the event store
    And nothing is published on the event bus
    And no snapshot is saved

  @repository.save-order
  Scenario: save appends, then publishes, then marks the changes committed, then saves the snapshot
    Given a repository with snapshotEvery = 3
    And an aggregate at committedVersion 1 with 2 uncommitted events
    When the repository saves it
    Then eventStore.appendToStream is called with the aggregate's stream ID, the 2 events and expectedVersion 1
    And then eventBus.publishAll with the 2 events
    And then markChangesAsCommitted
    And then snapshotStore.save, with a snapshot at version 3
    And the aggregate has no uncommitted events

  @repository.context-cleared-after-save
  Scenario Outline: save clears the aggregate's execution context, whatever happens
    Given an aggregate loaded inside a command whose ExecutionContext has correlationId C
    And <case>
    When the repository saves it
    And outside any pipeline, with the ambient ExecutionContext C2, the aggregate raises an event
    Then that event has correlationId C2, not C

    Examples:
      | case                                                |
      | the aggregate has uncommitted events                |
      | the aggregate has no uncommitted events             |
      | the event store's append throws, and save rethrows  |

  @repository.snapshot-every
  Scenario Outline: A save writes a snapshot when the new version is a multiple of snapshotEvery
    Given a repository with snapshotEvery = 3
    And an aggregate at committedVersion <from> with <count> uncommitted events
    When the repository saves it
    Then <snapshot>

    Examples:
      | from | count | snapshot                         |
      | 1    | 2     | a snapshot is saved at version 3 |
      | 3    | 1     | no snapshot is saved             |
      | 2    | 2     | no snapshot is saved             |

  # --- Snapshot failures (§6.2) ----------------------------------------------

  @repository.snapshot-failure-falls-back
  Scenario Outline: A failing snapshot store doesn't fail the repository
    Given an aggregate with events in its stream
    And a snapshotStore whose <operation> fails
    When the repository <action>
    Then <result>

    Examples:
      | operation  | action                                             | result                                                 |
      | loadLatest | loads the aggregate                                | the aggregate is loaded by a full replay of its stream |
      | save       | saves the aggregate at a multiple of snapshotEvery | the save succeeds and the command does not fail        |

  # --- StateRepository (§6.3, §15.4) -----------------------------------------

  @repository.state-save-order
  Scenario: StateRepository.save saves the state, then publishes, then marks the changes committed
    Given a StateRepository, and an aggregate with 2 uncommitted events
    When the StateRepository saves it
    Then saveState is called with the aggregate, then eventBus.publishAll with the 2 events, then markChangesAsCommitted
    And the aggregate has no uncommitted events

  @repository.state-publishes-events
  Scenario: An aggregate kept with repository('state') stores its state in its own table and still publishes its events
    Given an aggregate type built with repository('state') and its StateRepository
    When a command makes the aggregate raise an event, and the aggregate is saved
    Then saveState writes its state to its own table
    And nothing is appended to the event store
    And the event is published on the event bus
