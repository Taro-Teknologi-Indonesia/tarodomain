Feature: Command idempotency
  The CommandIdempotencyStore (§14.1) keeps one mark per command ID in
  processed_commands. The mark stores the first run's result: the command
  ID and each appended event's ID, type, stream ID and version, in append
  order. It is written once and never changed, so a repeat of the command
  gets the answer it may have missed (P5). Old marks are cleaned up by TTL.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @command-idempotency.result-stored
  Scenario: The mark stores the command's result
    Given a command whose run appended two events
    When markProcessed is called with the command ID and its result
    Then getResult returns the command ID
    And each event's eventId, eventType, streamId and version, in append order

  @command-idempotency.first-result-kept
  Scenario: A second mark for the same command ID changes nothing
    Given a command ID marked with a first result
    When markProcessed is called again for the command ID with another result
    Then getResult still returns the first result

  @command-idempotency.legacy-mark-duplicate
  Scenario: A repeat of a mark written before revision 2 answers duplicate with no events
    Given a processed_commands mark for command C written before revision 2, with no result
    When getResult(C) is called
    Then it returns null
    When a command with ID C is dispatched again
    Then the handler does not run
    And the CommandDispatchResult has status "duplicate" and events []

  @command-idempotency.delete-old
  Scenario: deleteOld removes marks older than the given time
    Given 2 marks processed before a time and 1 after it
    When deleteOld is called with that time
    Then it returns 2
    And only the mark processed after it remains

  @command-idempotency.queries
  Scenario: getProcessedAt, count and list read the marks
    Given commands C1 and C2 marked by handler "OpenAccountHandler", C1 at 2026-12-04T09:30:00.000Z
    And command C3 marked by handler "DepositHandler"
    When the marks are read
    Then getProcessedAt(C1) returns 2026-12-04T09:30:00.000Z
    And getProcessedAt of a command ID that has no mark returns null
    And getResult of a command ID that has no mark returns null
    And count() returns 3 and count("OpenAccountHandler") returns 2
    And list("OpenAccountHandler") returns the marks of C1 and C2 only, oldest processed_at first

  @command-idempotency.list-paging
  Scenario: list pages through a handler's marks, oldest first
    Given 120 commands marked by handler "DepositHandler", at increasing processed_at
    When list("DepositHandler") is called with no options
    Then it returns the 100 oldest marks, oldest first
    And with { maxCount: 10, offset: 100 } it returns the 101st to 110th
    And two marks with the same processed_at come in command_id order

  @command-idempotency.ttl-expired-runs-again
  Scenario Outline: A mark past its retention is removed, and its command or event runs again
    Given <table>, whose retention is <days> days
    And one mark made <older> days ago and one made <younger> days ago
    When the retention cleanup runs
    Then the mark made <older> days ago is removed and the one made <younger> days ago is kept
    And <again>

    Examples:
      | table              | days | older | younger | again                                                                                                     |
      | processed_commands | 7    | 8     | 6       | the removed mark's command ID, dispatched again, runs its handler again; the kept one's answers duplicate |
      | processed_events   | 30   | 31    | 29      | the removed mark's event, given to its handler again, is handled again; the kept one's is skipped         |
