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

  @command-idempotency.delete-old
  Scenario: deleteOld removes marks older than the given time
    Given 2 marks processed before a time and 1 after it
    When deleteOld is called with that time
    Then it returns 2
    And only the mark processed after it remains
