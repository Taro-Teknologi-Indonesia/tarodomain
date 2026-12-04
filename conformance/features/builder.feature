Feature: Builder
  TaroDomain.builder() (§25.1) sets defaults for the whole app and lets a
  command or an aggregate override them. The built Framework (§25.2)
  routes each command to the pipeline of its consistency mode (§11.3).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @builder.consistency-override
  Scenario Outline: A command's own consistency overrides the default
    Given an app built with .consistency('eventual')
    And OpenAccount registered with { consistency: 'strong' }
    And DepositMoney registered without a consistency
    When <command> is dispatched
    Then getConsistencyFor(<command>) returns <mode>
    And the command runs in the <mode> pipeline

    Examples:
      | command      | mode     |
      | OpenAccount  | strong   |
      | DepositMoney | eventual |

  @builder.snapshot-every-override
  Scenario Outline: An aggregate's own snapshotEvery overrides the global one
    Given an app built with .snapshotEvery(100)
    And the event-sourced aggregate BankAccount registered with .snapshotEvery(10)
    And the event-sourced aggregate Ledger registered without a snapshotEvery
    When <aggregate> is saved at each version from 1 to 100
    Then a snapshot is saved at versions <versions> only

    Examples:
      | aggregate   | versions                  |
      | BankAccount | 10, 20, 30, …, 90 and 100 |
      | Ledger      | 100                       |

  @builder.skip-validation
  Scenario Outline: skipValidation() builds without running the FrameworkValidator
    Given an app the FrameworkValidator would refuse: the saga type TransferSaga declares no steps
    When the app is built with <call>
    Then the FrameworkValidator is not run
    And build() returns a Framework, with no SAGA_STEPS_UNDECLARED error

    Examples:
      | call                  |
      | .skipValidation()     |
      | .disableValidation()  |
