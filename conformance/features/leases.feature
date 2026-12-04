Feature: Leases
  The LeaseStore (§24.4.2) keeps one holder per named job, until the
  lease expires. A worker
  replica acquires a job's lease to run it, renews it while it runs, and
  releases it. A lease saves work; it is not a lock.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @leases.acquire-free
  Scenario: A lease nobody holds can be acquired
    Given no holder holds the lease "saga-timeouts"
    When holder "a" calls acquire for it with a ttl
    Then acquire returns true
    And "a" holds the lease until now + ttl

  @leases.acquire-held-refused
  Scenario Outline: A held lease is refused to another holder before it expires
    Given holder "a" holds the lease "saga-timeouts", not yet expired
    When holder <holder> calls acquire for it with a ttl
    Then acquire returns <acquired>
    And <result>

    Examples:
      | holder | acquired | result                              |
      | "b"    | false    | "a" still holds the lease           |
      | "a"    | true     | "a" holds the lease until now + ttl |

  @leases.acquire-expired
  Scenario: An expired lease can be acquired by a new holder
    Given holder "a" held the lease "saga-timeouts", and its expires_at has passed
    When holder "b" calls acquire for it with a ttl
    Then acquire returns true
    And "b" holds the lease until now + ttl

  @leases.renew-held
  Scenario: Renewing a lease the holder still holds extends it
    Given holder "a" holds the lease "saga-timeouts", not yet expired
    When holder "a" calls renew for it with a ttl
    Then renew returns true
    And "a" holds the lease until now + ttl

  @leases.renew-lost
  Scenario: Renewing a lease another holder has taken returns false
    Given holder "a" held the lease "saga-timeouts" and let it expire
    And holder "b" has acquired it
    When holder "a" calls renew for it
    Then renew returns false
    And "b" still holds the lease

  @leases.release
  Scenario Outline: Only the holder can release a lease
    Given holder "a" holds the lease "saga-timeouts"
    When holder <holder> calls release for it
    Then <result>

    Examples:
      | holder | result                                      |
      | "a"    | the lease is free for any holder to acquire |
      | "b"    | "a" still holds the lease                   |

  @leases.worker-runs-under-lease
  Scenario Outline: Only the worker holding a job's lease runs the job
    Given two worker replicas, "a" and "b"
    And "a" holds the lease <lease>, not yet expired
    When both try the job on their interval
    Then "a" runs <job>
    But "b" is refused the lease and does not run it

    Examples:
      | lease             | job                        |
      | "sequencer"       | the Sequencer              |
      | "cron-dispatcher" | the CronDispatcher         |
      | "saga-timeouts"   | the saga timeout scheduler |
