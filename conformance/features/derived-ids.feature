Feature: Derived IDs
  A command a saga creates gets an ID derived from its inputs, not a fresh
  UUIDv7 (§2.2): from the saga type, the handled event and the command's
  index; from the stack entry for a compensating command; from the late
  step for a command that undoes one. Every port derives the same ID from
  the same inputs, and the framework applies it in handle (§13.1).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- The test vectors (§2.2) -----------------------------------------------

  @ids.saga-command-vector
  Scenario Outline: A saga's command ID matches the test vectors, whatever the case of the eventId
    Given the sagaType "TransferSaga"
    And the eventId "<eventId>"
    And the index <index>
    And the event's occurredAt <occurredAt>
    When the command ID is derived
    Then it is "<id>"
    And it is a valid UUIDv7

    Examples:
      | eventId                              | index | occurredAt               | id                                   |
      | 0190a5b2-7c3e-7000-8000-000000000001 | 0     | 2026-01-01T00:00:00.000Z | 019b76da-a800-7c31-920e-4dc7d8a061fd |
      | 0190A5B2-7C3E-7000-8000-000000000001 | 0     | 2026-01-01T00:00:00.000Z | 019b76da-a800-7c31-920e-4dc7d8a061fd |
      | 0190a5b2-7c3e-7000-8000-000000000001 | 10    | 2026-01-01T00:00:00.123Z | 019b76da-a87b-792a-b6cf-b02a943ffbe3 |

  @ids.compensation-command-vector
  Scenario: A compensating command's ID matches the test vector
    Given the sagaType "TransferSaga"
    And the sagaId "0190a5b2-7c3e-7000-8000-0000000000aa"
    And the stack entry at position 1 with stepName "refundWithdrawal"
    And the index 0
    And the saga's startedAt 2026-01-01T00:00:00.000Z
    When the compensating command ID is derived
    Then it is "019b76da-a800-72c5-bb95-a1ce0e8fb2dc"

  @ids.late-step-command-vector
  Scenario: The ID of a command that undoes a late step matches the test vector
    Given the sagaType "TransferSaga"
    And the sagaId "0190a5b2-7c3e-7000-8000-0000000000aa"
    And the late step's stepName "refundWithdrawal"
    And the index 0
    And the saga's startedAt 2026-01-01T00:00:00.000Z
    When the late-step command ID is derived
    Then it is "019b76da-a800-76ae-bbae-7d0b71e24743"

  # --- The framework applies it (§13.1) --------------------------------------

  @ids.saga-command-id-replaced
  Scenario: The derived ID replaces the one the saga handler gave
    Given a saga handler that returns a command with an id of its own
    When the saga handles an event
    Then the command's id is the one derived from the saga type, event.id, its index and event.occurredAt
    And not the id the handler gave
    When the saga handles the same event again
    Then the commands get the same IDs as before
