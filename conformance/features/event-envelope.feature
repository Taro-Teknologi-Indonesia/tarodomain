Feature: Event envelope
  Every DomainEvent and Command carries an envelope: id, correlationId,
  causationId and metadata (§2.1, §2.2, §28.1). Provided IDs must be UUIDs;
  missing ones are generated. An event has a name and a version, is frozen
  once raised, rehydrated or published, and serializes to a SerializedEvent;
  a command has a name the CommandRegistry finds its class by (§4.3). The
  ExecutionContext (§5.5) fills in correlationId, causationId and
  commandCausationId when an aggregate raises an event (§5.2), and a saga
  sets correlationId and causationId on the commands it dispatches (§13.1,
  §13.4, §28.2).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Names and defaults (§2.1, §2.2) ---------------------------------------

  @envelope.event-name-default-and-override
  Scenario Outline: An event's eventName is its class name unless its class declares one
    Given an event class <class> <declaration>
    When an event of that class is created
    Then its eventName is "<eventName>"

    Examples:
      | class        | declaration                                 | eventName      |
      | Deposited    | that declares no name                       | Deposited      |
      | Withdrawn    | that declares the name "MoneyWithdrawn"     | MoneyWithdrawn |
      | BigWithdrawn | that extends Withdrawn and declares no name | BigWithdrawn   |

  @envelope.event-version-default
  Scenario Outline: An event's eventVersion is "1.0.0" unless its class declares one
    Given an event class <class> <declaration>
    When an event of that class is created
    Then its eventVersion is "<eventVersion>"

    Examples:
      | class     | declaration                       | eventVersion |
      | Deposited | that declares no version          | 1.0.0        |
      | Withdrawn | that declares the version "1.2.0" | 1.2.0        |

  @envelope.defaults
  Scenario Outline: Envelope IDs that aren't provided are generated
    Given <a message> created with no id, correlationId or causationId
    Then its id is a new UUIDv7
    And its correlationId is a new UUID
    And its causationId is null
    And a second <message> created the same way has a different id and a different correlationId

    Examples:
      | a message | message |
      | an event  | event   |
      | a command | command |

  # --- Validation (§2.1, §2.2, §5.5) -----------------------------------------

  @envelope.invalid-ids-rejected
  Scenario Outline: A provided envelope ID must be a UUID of any version
    Given a <message> whose <field> is <value>
    When it is <made>
    Then <result>

    Examples:
      | message          | field              | value                                  | made    | result                                             |
      | event            | id                 | "not-a-uuid"                           | created | it is rejected with INVALID_EVENT_ID               |
      | event            | correlationId      | "not-a-uuid"                           | created | it is rejected with INVALID_CORRELATION_ID         |
      | event            | causationId        | "not-a-uuid"                           | created | it is rejected with INVALID_CAUSATION_ID           |
      | command          | id                 | "not-a-uuid"                           | created | it is rejected with INVALID_COMMAND_ID             |
      | command          | correlationId      | "not-a-uuid"                           | created | it is rejected with INVALID_COMMAND_CORRELATION_ID |
      | command          | causationId        | "not-a-uuid"                           | created | it is rejected with INVALID_COMMAND_CAUSATION_ID   |
      | ExecutionContext | correlationId      | "not-a-uuid"                           | set     | it is rejected with INVALID_CORRELATION_ID         |
      | ExecutionContext | causationId        | "not-a-uuid"                           | set     | it is rejected with INVALID_CAUSATION_ID           |
      | ExecutionContext | commandCausationId | "not-a-uuid"                           | set     | it is rejected with INVALID_CAUSATION_ID           |
      | ExecutionContext | commandCausationId | null                                   | set     | it is accepted, with commandCausationId null       |
      | event            | id                 | "0b6e3c1a-2f4d-4a8b-9c3e-5d7f1a2b3c4d" | created | it is accepted, with that id                       |
      | event            | causationId        | "0b6e3c1a-2f4d-4a8b-9c3e-5d7f1a2b3c4d" | created | it is accepted, with that causationId              |
      | event            | causationId        | null                                   | created | it is accepted, with causationId null              |
      | command          | id                 | "0b6e3c1a-2f4d-4a8b-9c3e-5d7f1a2b3c4d" | created | it is accepted, with that id                       |
      | command          | causationId        | null                                   | created | it is accepted, with causationId null              |

  # --- Freezing, serialization and rehydration (§2.1) ------------------------

  @envelope.event-frozen
  Scenario Outline: An event is frozen, with everything it holds, once it is raised, rehydrated or published
    When an event with a metadata entry and an object business field is <made>
    Then a change to any of its fields fails
    And so does a change to a metadata entry or to a field of the business field's object
    And every value is as it was

    Examples:
      | made                                                  |
      | raised by an aggregate                                |
      | rehydrated from stored data                           |
      | created directly and published on an InMemoryEventBus |

  @envelope.serialize-business-fields
  Scenario: Business fields serialize through JSON
    Given a Deposited event with a business field paidAt, the date 2026-01-01T00:00:00.000Z
    And a business field amount, a value object whose value is 100
    When it is serialized
    Then data's paidAt is the string "2026-01-01T00:00:00.000Z"
    And data's amount is 100
    And event_id, event_type, event_version, causation_id and correlation_id are its id, eventName, eventVersion, causationId and correlationId
    And occurred_at is its occurredAt as an ISO 8601 string

  @envelope.rehydrate
  Scenario Outline: rehydrate builds an event or a command without calling its constructor
    Given <a message> class whose constructor counts its calls
    When <a message> is built with rehydrate(data, init) from stored data
    Then the constructor was not called
    And the <message> has the stored envelope fields and business fields
    And it is frozen
    But rehydrate with an id "not-a-uuid" is rejected with <code>

    Examples:
      | a message | message | code               |
      | an event  | event   | INVALID_EVENT_ID   |
      | a command | command | INVALID_COMMAND_ID |

  # --- Commands (§2.2, §4.3) -------------------------------------------------

  @envelope.command-name-round-trip
  Scenario Outline: A command's commandName finds its class again when it is deserialized
    Given a command class <class> <declaration>, registered in the CommandRegistry
    When a command of that class is serialized, and deserialized through the CommandRegistry
    Then its commandName and the serialized command_type are "<commandName>"
    And the deserialized command is a <class> with the same id and business fields

    Examples:
      | class            | declaration                                     | commandName      |
      | DepositMoney     | that declares no name                           | DepositMoney     |
      | WithdrawMoney    | that declares the name "Withdraw"               | Withdraw         |
      | BigWithdrawMoney | that extends WithdrawMoney and declares no name | BigWithdrawMoney |

  @envelope.serialized-command
  Scenario: A command serializes to a SerializedCommand
    Given a command with an id, a correlationId, a causationId, a metadata entry, a timestamp and business fields
    When it is serialized
    Then command_id is its id and command_type its commandName
    And causation_id and correlation_id are its causationId and correlationId
    And data holds its business fields and metadata its metadata
    And timestamp is its timestamp as an ISO 8601 string

  @envelope.command-frozen
  Scenario Outline: A command is frozen, with everything it holds, once it is dispatched or rehydrated
    When a command with a metadata entry and an object business field is <made>
    Then a change to any of its fields fails
    And so does a change to a metadata entry or to a field of the business field's object
    And every value is as it was

    Examples:
      | made                                |
      | dispatched                          |
      | rehydrated from a SerializedCommand |

  # --- The ExecutionContext (§5.2, §5.5) -------------------------------------

  @envelope.context-enriches-events
  Scenario: Events raised in an ExecutionContext carry its IDs
    Given the ExecutionContext is set from a command
    When an aggregate raises an event
    Then the event's correlationId is the command's correlationId
    And its causationId is the command's id

  @envelope.command-causation-id
  Scenario Outline: An event raised for a command carries the command's causationId as commandCausationId
    Given a command with id "0190a5b2-7c3e-7000-8000-000000000c02", correlationId "0190a5b2-7c3e-7000-8000-0000000000aa" and causationId <causation>
    When the command is dispatched and its handler raises an event
    Then the event's causationId is "0190a5b2-7c3e-7000-8000-000000000c02"
    And its commandCausationId is <causation>
    When the event is appended to the event store and loaded back
    Then the stored row's command_causation_id is <causation>
    And the loaded event's commandCausationId is <causation>
    But an event raised with no ExecutionContext set has commandCausationId null

    Examples:
      | causation                                                        |
      | null, a root command                                             |
      | "0190a5b2-7c3e-7000-8000-000000000e01", the event that caused it |

  @envelope.aggregate-context-first
  Scenario: An aggregate's own context comes before the ambient one
    Given an aggregate the repository loaded while the ExecutionContext held correlationId C1 and causationId K1
    When it raises an event while the ambient ExecutionContext holds C2 and K2
    Then the event's correlationId is C1 and its causationId K1
    When a new aggregate made by a static factory raises an event while the ambient ExecutionContext holds C2 and K2
    Then that event's correlationId is C2 and its causationId K2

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
