Feature: Catch-up
  Events whose appends commit in another order than their IDs were taken
  all reach the read model (§3.1, §18.3, P4). The exact interleaving is
  replay case replay.p4-commit-out-of-id-order; this feature checks the
  same promise end to end, under concurrent commits.

  @eventual
  Scenario: Concurrent deposits all reach the read model
    Given 10 accounts "acct-1" to "acct-10" with 0
    When 100 deposits of 1 are sent at the same time, spread evenly over "acct-1" to "acct-10"
    Then every answer is 200 with status "processed"
    And the balance of each of "acct-1" to "acct-10" is 10

  @eventual
  Scenario: Concurrent transfers all complete
    Given 10 accounts "acct-1" to "acct-10" with 100
    When each of "acct-1" to "acct-10" transfers 10 to the next one, at the same time
    Then every answer is 200 with status "processed"
    And the balance of each of "acct-1" to "acct-10" is 100
    And every saga of those commands is "COMPLETED"
