Feature: Validation
  build() runs the FrameworkValidator (§29.1). It checks everything first,
  then throws one error listing every issue, each with its own code and
  the registration it is about. The error's code is the issues' code when
  they all share one, otherwise INVALID_CONFIGURATION.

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
