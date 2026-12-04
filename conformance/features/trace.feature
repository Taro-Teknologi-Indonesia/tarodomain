Feature: Correlation trace
  CorrelationTrace (§28.3) loads a correlation ID's events from the event
  store and builds their causation tree. An event's causationId is the
  command that raised it (§28.2), and its commandCausationId the event, or
  null, that caused that command (§2.1, §5.5), so the tree links each
  command to the event before it though commands are not stored.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @trace.causation-tree
  Scenario: buildTree hangs each command under the event that caused it
    Given a root command cmd-1, with correlationId corr-1 and causationId null, whose handler raises TransferStarted evt-1
    And a saga that handles evt-1 and dispatches command cmd-2, with correlationId corr-1 and causationId evt-1, whose handler raises MoneyWithdrawn evt-2
    And an event evt-3 of type MoneyDeposited, appended after evt-2 with correlationId corr-1, causationId cmd-3 and commandCausationId evt-9, an event not in the store
    And an event evt-4 of type AccountFrozen, appended after evt-3 with correlationId corr-1, causationId null and commandCausationId null
    When CorrelationTrace.trace is called with the event store and corr-1
    Then it returns 4 entries, for evt-1, evt-2, evt-3 and evt-4, in position order
    And the entry for evt-1 has causationId cmd-1 and commandCausationId null
    And the entry for evt-2 has causationId cmd-2 and commandCausationId evt-1
    When CorrelationTrace.buildTree is called with the entries
    Then it returns a root node with id corr-1, whose children are command cmd-1, then command cmd-3, then event evt-4
    And command cmd-1's one child is event evt-1, with eventType TransferStarted
    And event evt-1's one child is command cmd-2
    And command cmd-2's one child is event evt-2, with eventType MoneyWithdrawn
    And command cmd-3 hangs under the root, since evt-9 is not among the entries, and its one child is event evt-3
    And event evt-4, with eventType AccountFrozen, hangs under the root, since its causationId is null, and has no children
