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
  Scenario Outline: A position is given only after its append commits, never below one already given
    Given append A takes its seq before append B
    And B commits before A
    When <runs>
    Then <positions>
    And no event got a position before its append committed
    And no reader sees position p + 1 before position p

    Examples:
      | runs                                                                       | positions                                                       |
      | the Sequencer runs after B commits and before A commits, then again after A | B gets position p in the first run, and A gets p + 1 in the second |
      | the Sequencer runs once, after both have committed                         | A gets position p and B gets p + 1, in the order they were inserted |

  @sequencer.overlapping-runs
  Scenario: Two overlapping Sequencer runs still give each event one position
    Given a Sequencer run whose lease has expired
    And a second Sequencer run that starts alongside it
    When both run over the same committed events
    Then each event gets exactly one position
    And no position is given below one already given, and the two runs commit one after the other, through the counter's lock
