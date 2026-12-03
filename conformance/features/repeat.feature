Feature: Repeat
  A command sent again with the same x-command-id is answered from the
  first run's result, and changes nothing (§14.1, §26.1, P5).

  @strong @eventual
  Scenario: The same x-command-id twice
    Given an account "alice" with 100
    When "alice" deposits 50 with command ID "dep-1"
    Then the answer is 200 with status "processed"
    When "alice" deposits 50 with command ID "dep-1"
    Then the answer is 200 with status "duplicate"
    And the answer has the commandId and events of the first answer for "dep-1"
    And the balance of "alice" is 150

  @strong @eventual
  Scenario: A repeat with a different body is still a repeat
    Given an account "alice" with 100
    When "alice" deposits 50 with command ID "dep-1"
    And "alice" deposits 70 with command ID "dep-1"
    Then the answer is 200 with status "duplicate"
    And the answer has the commandId and events of the first answer for "dep-1"
    And the balance of "alice" is 150

  @strong @eventual
  Scenario: Without x-command-id every request is a new command
    Given an account "alice" with 100
    When "alice" deposits 50
    And "alice" deposits 50
    Then the answer is 200 with status "processed"
    And the balance of "alice" is 200

  @strong @eventual
  Scenario: An x-command-id that isn't a UUID
    Given an account "alice" with 100
    When "alice" deposits 50 with the raw command ID "not-a-uuid"
    Then the answer is an error 400 with code "INVALID_COMMAND_ID"
    And the balance of "alice" is 100
