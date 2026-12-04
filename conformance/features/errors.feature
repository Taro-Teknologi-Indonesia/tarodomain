Feature: Errors
  Every framework error is a FrameworkError with a code and a category
  (§22.3). The category sets whether the error is retryable and its HTTP
  status (§22.1); each code belongs to one category (§22.2). An error that
  isn't a FrameworkError counts as infrastructure. toLogEntry logs domain
  errors as warnings, everything else as errors.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @errors.categories
  Scenario Outline: Each code of §22.2 has its category, retryable flag and HTTP status
    Given a FrameworkError with code <code>
    Then its category is <category>
    And its retryable is <retryable>
    And its httpStatus is <status>

    Examples:
      | code                             | category       | retryable | status |
      | COMMAND_ALREADY_PROCESSED        | domain         | false     | 400    |
      | INVALID_EVENT_ID                 | domain         | false     | 400    |
      | INVALID_CORRELATION_ID           | domain         | false     | 400    |
      | INVALID_CAUSATION_ID             | domain         | false     | 400    |
      | AGGREGATE_ALREADY_EXISTS         | domain         | false     | 400    |
      | AGGREGATE_NOT_FOUND              | domain         | false     | 400    |
      | INVALID_AGGREGATE_STATE          | domain         | false     | 400    |
      | COMMAND_VALIDATION               | domain         | false     | 400    |
      | INVALID_COMMAND_ID               | domain         | false     | 400    |
      | INVALID_COMMAND_CORRELATION_ID   | domain         | false     | 400    |
      | INVALID_COMMAND_CAUSATION_ID     | domain         | false     | 400    |
      | SAGA_ALREADY_COMPLETED           | domain         | false     | 400    |
      | SAGA_ALREADY_STARTED             | domain         | false     | 400    |
      | SAGA_NOT_STARTED                 | domain         | false     | 400    |
      | COMPENSATION_FAILED              | domain         | false     | 400    |
      | SAGA_COMPENSATION_STUCK          | domain         | false     | 400    |
      | SAGA_TIMEOUT                     | domain         | false     | 400    |
      | INVALID_SAGA_TRANSITION          | domain         | false     | 400    |
      | VALUE_OBJECT_INVALID             | domain         | false     | 400    |
      | INCOMPARABLE_VALUE               | domain         | false     | 400    |
      | VALUE_OBJECT_CONSTRUCTION_FAILED | domain         | false     | 400    |
      | OPTIMISTIC_CONCURRENCY           | concurrency    | true      | 409    |
      | CONCURRENT_MODIFICATION          | concurrency    | true      | 409    |
      | SAGA_EVENT_EARLY                 | concurrency    | true      | 409    |
      | INTERNAL_ERROR                   | infrastructure | true      | 500    |
      | EVENT_STORE_ERROR                | infrastructure | true      | 500    |
      | EVENT_APPEND_FAILED              | infrastructure | true      | 500    |
      | EVENT_LOAD_FAILED                | infrastructure | true      | 500    |
      | STREAM_NOT_FOUND                 | infrastructure | true      | 500    |
      | SNAPSHOT_STORE_ERROR             | infrastructure | true      | 500    |
      | SNAPSHOT_LOAD_FAILED             | infrastructure | true      | 500    |
      | SNAPSHOT_SAVE_FAILED             | infrastructure | true      | 500    |
      | EVENT_BUS_ERROR                  | infrastructure | true      | 500    |
      | EVENT_PUBLISH_FAILED             | infrastructure | true      | 500    |
      | EVENT_HANDLER_FAILED             | infrastructure | true      | 500    |
      | SAGA_STORE_ERROR                 | infrastructure | true      | 500    |
      | PROJECTION_ERROR                 | infrastructure | true      | 500    |
      | PROJECTION_HANDLER_FAILED        | infrastructure | true      | 500    |
      | PROJECTION_IDEMPOTENCY_VIOLATION | infrastructure | true      | 500    |
      | QUEUE_ERROR                      | infrastructure | true      | 500    |
      | SERIALIZATION_ERROR              | infrastructure | true      | 500    |
      | OPERATION_TIMEOUT                | infrastructure | true      | 500    |
      | DEAD_LETTER                      | infrastructure | true      | 500    |
      | SAGA_STEPS_UNDECLARED            | configuration  | false     | 500    |
      | SCHEMA_MISMATCH                  | configuration  | false     | 500    |
      | MISSING_EVENT_HANDLER            | configuration  | false     | 500    |
      | UNKNOWN_EVENT_TYPE               | configuration  | false     | 500    |
      | DUPLICATE_EVENT_REGISTRATION     | configuration  | false     | 500    |
      | EVENT_VERSION_MISMATCH           | configuration  | false     | 500    |
      | COMMAND_HANDLER_NOT_REGISTERED   | configuration  | false     | 500    |
      | INVALID_CONFIGURATION            | configuration  | false     | 500    |
      | MISSING_DEPENDENCY               | configuration  | false     | 500    |
      | AGGREGATE_NOT_REGISTERED         | configuration  | false     | 500    |
      | PROJECTION_NOT_REGISTERED        | configuration  | false     | 500    |
      | SAGA_NOT_REGISTERED              | configuration  | false     | 500    |
      | CIRCULAR_DEPENDENCY              | configuration  | false     | 500    |

  @errors.unknown-error-retried
  Scenario: An error that isn't a FrameworkError is retried
    Given an error that isn't a FrameworkError, such as a network or driver failure
    When shouldRetry is asked about it
    Then it counts as infrastructure
    And shouldRetry returns true, so it is retried rather than dead-lettered or skipped

  @errors.user-defined-code
  Scenario: A user-defined code on a DomainError subclass keeps the domain category
    Given user code that defines InsufficientFundsError extends DomainError, with code "INSUFFICIENT_FUNDS"
    When an InsufficientFundsError is made
    Then its code is "INSUFFICIENT_FUNDS"
    And its category is domain
    And its retryable is false
    And its httpStatus is 400

  @errors.non-framework-http-answer
  Scenario: An error that isn't a FrameworkError reaches an HTTP caller as INTERNAL_ERROR
    Given a command handler that throws an error that isn't a FrameworkError, with the message "connection to 10.0.0.5 refused"
    When the command is POSTed
    Then the answer's status is 500
    And body.error has code INTERNAL_ERROR, category infrastructure, retryable true and message "Internal error"
    And nothing of the original error is in the answer: not its message, its type, its stack or its cause

  @errors.log-level
  Scenario Outline: toLogEntry logs only domain errors as warnings
    Given a FrameworkError with code <code>, of category <category>
    When toLogEntry is called on it
    Then the entry's level is <level>

    Examples:
      | code                           | category       | level   |
      | AGGREGATE_NOT_FOUND            | domain         | warning |
      | OPTIMISTIC_CONCURRENCY         | concurrency    | error   |
      | EVENT_APPEND_FAILED            | infrastructure | error   |
      | COMMAND_HANDLER_NOT_REGISTERED | configuration  | error   |
