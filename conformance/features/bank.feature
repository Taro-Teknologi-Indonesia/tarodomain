Feature: Bank
  The bank example every port serves (conformance/README.md): accounts,
  deposits, withdrawals, and transfers run by TransferSaga, which
  compensates a transfer whose credit is rejected.

  @strong @eventual
  Scenario: Open an account
    When "alice" opens an account with 100
    Then the answer is 200 with status "processed"
    And the balance of "alice" is 100

  @strong @eventual
  Scenario: Deposit and withdraw
    Given an account "alice" with 100
    When "alice" deposits 50
    Then the answer is 200 with status "processed"
    When "alice" withdraws 30
    Then the answer is 200 with status "processed"
    And the balance of "alice" is 120

  @strong @eventual
  Scenario: A withdrawal over the balance is rejected
    Given an account "alice" with 100
    When "alice" withdraws 150
    Then the answer is an error 400 with code "INSUFFICIENT_FUNDS"
    And the balance of "alice" is 100

  @strong @eventual
  Scenario: Deposit to an account that doesn't exist
    When "nobody" deposits 50
    Then the answer is an error 400 with code "AGGREGATE_NOT_FOUND"

  @strong @eventual
  Scenario: Transfer
    Given an account "alice" with 100
    And an account "bob" with 20
    When "alice" transfers 40 to "bob"
    Then the answer is 200 with status "processed"
    And the balance of "alice" is 60
    And the balance of "bob" is 60
    And the saga of the last command is "COMPLETED"
    And the trace of the last command has events "TransferDebited, TransferCredited"

  @strong @eventual
  Scenario: A transfer to a closed account is compensated
    Given an account "alice" with 100
    And a closed account "carol"
    When "alice" transfers 40 to "carol"
    Then the answer is 200 with status "processed"
    And the saga of the last command is "FAILED"
    And the balance of "alice" is 100
    And the balance of "carol" is 0
    And the trace of the last command has events "TransferDebited, TransferCreditRejected, TransferRefunded"

  @strong
  Scenario: In strong mode a transfer is done when the answer comes
    The saga runs nested in the TransferMoney command's unit of work, so it
    has saved every step and completed before the answer (P15, P18).
    Given an account "alice" with 100
    And an account "bob" with 20
    When "alice" transfers 40 to "bob"
    Then the answer is 200 with status "processed"
    And right away the balance of "bob" is 60
    And right away the saga of the last command is "COMPLETED"
