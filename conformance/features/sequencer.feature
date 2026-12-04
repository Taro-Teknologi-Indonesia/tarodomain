Feature: Sequencer
  Where the order appends take their seq is not their commit order, a
  Sequencer gives events their positions after they commit (§24.4.1). Each
  run holds the event-position counter under a lock, so runs commit one at
  a time. It runs under a lease (§24.4.2), but correctness comes from the
  counter's lock. These cases apply to a port with a Sequencer.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @sequencer.positions-in-commit-order
  Scenario: Positions follow commit order, not the order seq values were taken
    Given two appends that take their seq in one order
    And commit in the other order
    When the Sequencer runs
    Then the events get positions in commit order
    And no reader sees position p + 1 before position p

  @sequencer.overlapping-runs
  Scenario: Two overlapping Sequencer runs still give each event one position
    Given a Sequencer run whose lease has expired
    And a second Sequencer run that starts alongside it
    When both run over the same committed events
    Then each event gets exactly one position
    And the positions are in commit order, through the counter's lock
