Feature: HTTP endpoints
  Every entry point that takes commands over HTTP follows the rules of
  §26.1: the x-command-id header sets the command's ID, and the answer is
  the CommandDispatchResult (§4.2) as JSON, a repeat included (§14.1).
  GET /health reports whether the database answers (§26.4). An error
  answer's body comes from toHttpResponse (§22.3).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  # --- Commands --------------------------------------------------------------

  @http.processed-answer
  Scenario: A POSTed command answers its result with status processed
    Given a command not yet processed
    When it is POSTed
    Then the answer is the command's CommandDispatchResult as JSON
    And its status is "processed"
    And its events are the events the command appended, in order

  @http.duplicate-answer
  Scenario: A repeated x-command-id answers duplicate with the first run's result
    Given a command POSTed with an x-command-id and answered "processed"
    When the same request is POSTed again with the same x-command-id
    Then the answer is 200 with status "duplicate"
    And its commandId and events are the first run's
    And it is not an error answer

  @http.invalid-command-id
  Scenario: An x-command-id that isn't a UUID is refused
    When a command is POSTed with an x-command-id that isn't a UUID
    Then the answer is 400 with error code INVALID_COMMAND_ID
    And the command is not dispatched

  # --- Health ----------------------------------------------------------------

  @http.health
  Scenario Outline: GET /health reports whether the database answers
    Given a database that <answers or not>
    When GET /health is requested
    Then the answer is <status code> with status "<status>"
    And no migration is run and no lease is taken

    Examples:
      | answers or not  | status code | status      |
      | answers         | 200         | ok          |
      | does not answer | 503         | unavailable |

  # --- Errors ----------------------------------------------------------------

  @http.error-body
  Scenario Outline: An error answer's body says what the error is
    Given a request that fails with a <category> error
    When the error is answered
    Then body.error holds its code, category, message and retryable
    And body.error <has context or not>
    But it never holds the error's cause

    Examples:
      | category       | has context or not                           |
      | domain         | holds its context, since the answer is a 4xx |
      | infrastructure | holds no context, since the answer is a 5xx  |
