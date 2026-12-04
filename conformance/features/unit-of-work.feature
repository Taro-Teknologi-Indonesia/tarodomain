Feature: Unit of work
  The UnitOfWork (§11.4) is the transaction boundary over the stores: it
  collects writes and commits them atomically, or rolls them all back.
  begin() while one is active joins it, so only the outermost pipeline
  commits or rolls back (P15). A read inside a unit of work sees the unit's
  own writes, also where the writes wait in one batch until commit (P18).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @unit-of-work.commit-atomic
  Scenario Outline: A commit writes everything the unit collected, or nothing
    Given a unit of work that has collected several writes
    And <which write> fails
    When commit is called
    Then <result>

    Examples:
      | which write | result                     |
      | no write    | every write is committed   |
      | one write   | none of the writes is kept |

  @unit-of-work.rollback-discards
  Scenario: A rollback discards every collected write
    Given a unit of work that has collected several writes
    When rollback is called
    Then none of the writes is kept

  @unit-of-work.execute
  Scenario Outline: execute begins, runs the work and commits, or rolls back and rethrows
    Given no unit of work is active
    When execute is called with work that <work>
    Then isActive is true while the work runs
    And <result>
    And isActive is false afterwards

    Examples:
      | work                                | result                                                  |
      | collects writes and returns 42      | the writes are committed and execute returns 42         |
      | collects writes and throws an error | the writes are discarded and execute rethrows the error |

  @unit-of-work.execute-joins
  Scenario Outline: execute inside an active unit of work joins it
    Given a unit of work is active, begun by its owner
    When execute is called with work that <work>
    Then no new unit of work is begun, and the work runs in the active one
    And execute neither commits nor rolls back: <after>
    And isActive is still true afterwards

    Examples:
      | work                                | after                                                                                  |
      | collects writes and returns 42      | execute returns 42, and its writes are committed when the owner calls commit           |
      | collects writes and throws an error | execute rethrows the error, and its writes are discarded when the owner calls rollback |

  @unit-of-work.nested-begin-joins
  Scenario Outline: A nested begin joins the active unit of work
    Given a unit of work is active
    When begin is called again, writes are collected, and the inner pipeline finishes
    Then no new unit of work is begun and isActive stays true
    And the inner pipeline neither commits nor rolls back
    And when the outermost pipeline calls <call>, <result>

    Examples:
      | call     | result                                       |
      | commit   | the inner and outer writes are all committed |
      | rollback | the inner and outer writes are all discarded |

  @unit-of-work.reads-own-writes
  Scenario: A load inside a unit of work sees the unit's own save
    Given a unit of work is active
    And a saga stored with version 1 is saved in it with expectedVersion = 1
    When sagaStore.load is called for the saga in the same unit of work
    Then it returns the saga as the unit last saved it, with version 2
    And the next save in the unit expects version 2
