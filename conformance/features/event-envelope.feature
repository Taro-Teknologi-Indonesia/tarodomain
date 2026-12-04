Feature: Event envelope
  Every DomainEvent and Command carries an envelope: id, correlationId,
  causationId and metadata (§2.1, §2.2, §28.1). Provided IDs must be UUIDs.
  The ExecutionContext (§5.5) fills in correlationId and causationId when
  an aggregate raises an event (§5.2), and a saga sets them on the commands
  it dispatches (§13.1, §13.4, §28.2).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Validation (§2.1, §2.2) -----------------------------------------------

  @envelope.invalid-ids-rejected
  Scenario Outline: A provided envelope ID that isn't a UUID is rejected
    Given a <message> whose <field> is "not-a-uuid"
    When it is created
    Then it is rejected with <code>

    Examples:
      | message | field         | code                           |
      | event   | id            | INVALID_EVENT_ID               |
      | event   | correlationId | INVALID_CORRELATION_ID         |
      | event   | causationId   | INVALID_CAUSATION_ID           |
      | command | id            | INVALID_COMMAND_ID             |
      | command | correlationId | INVALID_COMMAND_CORRELATION_ID |
      | command | causationId   | INVALID_COMMAND_CAUSATION_ID   |

  # --- The ExecutionContext (§5.2, §5.5) -------------------------------------

  @envelope.context-enriches-events
  Scenario: Events raised in an ExecutionContext carry its IDs
    Given the ExecutionContext is set from a command
    When an aggregate raises an event
    Then the event's correlationId is the command's correlationId
    And its causationId is the command's id

  @envelope.nested-scope-restores-context
  Scenario: A nested ExecutionContext scope sees the enclosing one and restores it
    Given an ExecutionContext.run scope with a correlationId, a causationId and an active unit of work
    When work runs in a nested ExecutionContext.run scope
    Then it sees the enclosing scope's values
    And it finds the enclosing unit of work active and joins it
    When the nested scope ends
    Then the enclosing context is back

  # --- Saga commands (§13.1, §13.4, §28.2) -----------------------------------

  @envelope.saga-command-envelope
  Scenario: A saga's command is correlated to the saga and caused by the event
    Given a saga with a sagaId
    When it handles an event and dispatches a command
    Then the command's correlationId is the sagaId
    And its causationId is the handled event's id
