Feature: Command bus
  The CommandDispatcher (§4.2) finds a command's handler through the
  CommandRegistry (§4.3) and runs it, for one command or a batch.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @command-bus.unregistered-command
  Scenario: A command with no registered handler can't be dispatched
    Given a CommandDispatcher with a handler registered for DepositMoney and none for CloseAccount
    Then canDispatch returns true for a DepositMoney command and false for a CloseAccount command
    When resolve is called for a CloseAccount command
    Then it throws COMMAND_HANDLER_NOT_REGISTERED
    When a CloseAccount command is dispatched
    Then dispatch throws COMMAND_HANDLER_NOT_REGISTERED

  @command-bus.dispatch-all-continue-on-error
  Scenario: dispatchAll with continueOnError dispatches the commands after a failing one
    Given three commands, of which the second's handler throws
    When dispatchAll is called with them and continueOnError = true
    Then the three handlers run, in order
    And dispatchAll returns a BatchDispatchResult and doesn't throw
    And the result holds the first and third commands' results and the second's error
