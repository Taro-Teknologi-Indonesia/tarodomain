Feature: Dependency injection
  The Container (§23.2) resolves a Token<T> (§23.1) to an instance made by
  the factory bound to it, under one of three lifetimes: singleton,
  transient and request. A token with no binding, and a cycle of factories,
  are errors (§22.2).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @di.missing-dependency
  Scenario: A token with no binding is missing
    Given a Container where the token "Clock" is bound and the token "Mailer" is not
    When "Mailer" is resolved
    Then resolve throws MissingDependencyError, with code MISSING_DEPENDENCY
    And resolveOrNull of "Mailer" returns null
    And has returns false for "Mailer" and true for "Clock"

  @di.lifetimes
  Scenario Outline: Each lifetime decides when a new instance is made
    Given a root Container with the token "Service" bound <how>
    And two scopes, A and B, made from it with createScope
    When "Service" is resolved twice from scope A and once from scope B
    Then <instances>

    Examples:
      | how                                   | instances                                                                   |
      | with bindSingleton                    | all three are one instance, the one a resolve from the root gives           |
      | with bindTransient                    | all three are different instances                                           |
      | with bindScoped, the request lifetime | the two from A are one instance, and the one from B is a different instance |
      | with bindInstance of an instance I    | all three are I, the instance a resolve from the root gives too             |

  @di.request-from-root
  Scenario: A request binding resolved from the root is refused
    Given a root Container with the token "UnitOfWork" bound with bindScoped, the request lifetime
    When "UnitOfWork" is resolved from the root container
    Then resolve throws an error with code INVALID_CONFIGURATION
    And no instance is kept in the root
    But "UnitOfWork" resolved from a scope made with createScope gives an instance

  @di.circular-dependency
  Scenario: A cycle of factories is refused
    Given a Container where the factory of "A" resolves "B" and the factory of "B" resolves "A"
    When "A" is resolved
    Then resolve throws CircularDependencyError, with code CIRCULAR_DEPENDENCY
