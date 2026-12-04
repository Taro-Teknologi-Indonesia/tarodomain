Feature: Errors
  Every framework error is a FrameworkError with a code and a category
  (§22.3). The category sets whether the error is retryable and its HTTP
  status (§22.1); each code belongs to one category (§22.2). An error that
  isn't a FrameworkError counts as infrastructure.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @errors.categories
  Scenario Outline: Each code has its category, retryable flag and HTTP status
    Given a FrameworkError with code <code>
    Then its category is <category>
    And its retryable is <retryable>
    And its httpStatus is <status>

    Examples:
      | code                           | category       | retryable | status |
      | COMMAND_ALREADY_PROCESSED      | domain         | false     | 400    |
      | INVALID_COMMAND_ID             | domain         | false     | 400    |
      | SAGA_COMPENSATION_STUCK        | domain         | false     | 400    |
      | OPTIMISTIC_CONCURRENCY         | concurrency    | true      | 409    |
      | SAGA_EVENT_EARLY               | concurrency    | true      | 409    |
      | EVENT_APPEND_FAILED            | infrastructure | true      | 500    |
      | COMMAND_HANDLER_NOT_REGISTERED | configuration  | false     | 500    |

  @errors.unknown-error-retried
  Scenario: An error that isn't a FrameworkError is retried
    Given an error that isn't a FrameworkError, such as a network or driver failure
    When shouldRetry is asked about it
    Then it counts as infrastructure
    And shouldRetry returns true, so it is retried rather than dead-lettered or skipped
