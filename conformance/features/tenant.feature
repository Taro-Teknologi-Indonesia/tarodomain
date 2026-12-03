Feature: Tenant
  x-tenant-id sets the command's tenant, and every event and saga command
  in the chain inherits it (§26.1, §28.2, P6). The framework records the
  tenant and checks nothing.

  @strong @eventual
  Scenario: The tenant reaches the saga's commands and the stored events
    Given an account "alice" with 100 for tenant "acme"
    And an account "bob" with 20 for tenant "acme"
    When "alice" transfers 40 to "bob" for tenant "acme"
    Then the answer is 200 with status "processed"
    And the saga of the last command is "COMPLETED"
    And every event in the trace of the last command has tenant "acme"
    And the trace of the last command has events "TransferDebited, TransferCredited"
    And the saga of the last command has tenant "acme"

  @strong @eventual
  Scenario: No header, no tenant
    Given an account "alice" with 100
    And an account "bob" with 20
    When "alice" transfers 40 to "bob"
    Then the saga of the last command is "COMPLETED"
    And every event in the trace of the last command has no tenant
    And the saga of the last command has no tenant

  @strong @eventual
  Scenario: An empty header is no header
    When "alice" opens an account with 100 for tenant ""
    Then the answer is 200 with status "processed"
    And every event in the trace of the last command has no tenant
