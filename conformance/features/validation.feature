Feature: Validation
  build() runs the FrameworkValidator (§29.1). It checks everything first,
  then throws one error listing every issue, each with its own code and
  the registration it is about. The error's code is the issues' code when
  they all share one, otherwise INVALID_CONFIGURATION. At dispatch time the
  DispatchGuard checks that a command has a handler, that an event's type
  is registered, and that a projection has a handler for an event (§29.2).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @validation.all-issues-one-error
  Scenario Outline: Every issue is reported in one error
    Given an app where <issues>
    When the app is built
    Then build() throws one error with code <code>
    And it lists <listed>

    Examples:
      | issues                                                                           | code                  | listed                                                                                  |
      | saga type A declares no steps, and saga type B's continueWhen event has no step  | SAGA_STEPS_UNDECLARED | both issues, each SAGA_STEPS_UNDECLARED, naming A, and B and its event                  |
      | saga type A declares no steps, and two projections are registered under one name | INVALID_CONFIGURATION | both issues, the first SAGA_STEPS_UNDECLARED naming A, the second naming the projection |
      | a saga type's compensationWindow equals its timeout                              | INVALID_CONFIGURATION | that one issue, naming the saga type                                                    |

  @validation.startup-errors
  Scenario Outline: build() fails on an app the FrameworkValidator refuses
    Given an app where <issue>
    When the app is built
    Then build() throws one error
    And it lists that one issue, naming <registration>

    Examples:
      | issue                                                                                     | registration      |
      | the aggregate BankAccount is registered twice                                             | BankAccount       |
      | the command OpenAccount is registered twice                                               | OpenAccount       |
      | the saga type TransferSaga is registered twice                                            | TransferSaga      |
      | two projections are registered under the name BalanceProjection                           | BalanceProjection |
      | the state-mode aggregate Customer has no stateRepositoryFactory                           | Customer          |
      | the saga type TransferSaga has no startsWhen handler                                      | TransferSaga      |
      | the projection BalanceProjection has no on[EventName] handler                             | BalanceProjection |
      | the projection BalanceProjection handles MoneyWithdrawn, which isn't in the EventRegistry | MoneyWithdrawn    |

  @validation.dispatch-guard
  Scenario Outline: The DispatchGuard checks what is dispatched
    Given a built app whose projectionMode is <mode>
    When <dispatched>
    Then <outcome>

    Examples:
      | mode                 | dispatched                                                          | outcome                                                  |
      | skip, warn or strict | a command whose class has no registered handler is dispatched       | it is refused with COMMAND_HANDLER_NOT_REGISTERED        |
      | skip, warn or strict | an event whose type isn't in the EventRegistry is dispatched        | it is refused with UNKNOWN_EVENT_TYPE                    |
      | skip                 | an event is dispatched to a projection with no handler for its type | the projection skips the event, and no warning is logged |
      | warn                 | an event is dispatched to a projection with no handler for its type | the projection skips the event, and a warning is logged  |
      | strict               | an event is dispatched to a projection with no handler for its type | the dispatch throws a configuration error                |
