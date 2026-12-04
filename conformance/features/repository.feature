Feature: Repository
  The EventSourcedRepository (§6.2) loads an aggregate from its latest
  snapshot and the events after it, and saves its uncommitted events, then
  a snapshot every snapshotEvery versions. Snapshots are non-critical: the
  repository works without them.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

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
