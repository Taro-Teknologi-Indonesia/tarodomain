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
  Scenario Outline: dispatchAll reports each command's outcome in order and never throws for a failing one
    Given four commands, in order: C1, which succeeds; C2, whose ID is already marked processed; C3, whose handler throws an error with code "INSUFFICIENT_FUNDS" and message "balance 10, needs 50"; and C4, which succeeds
    When dispatchAll is called with them and <option>
    Then dispatchAll returns a BatchDispatchResult and doesn't throw
    And each command it dispatches runs through its own pipeline run, after the one before it
    And results[0] is { status 'processed', commandId C1's id, events C1's EventRefs }
    And results[1] is { status 'duplicate', commandId C2's id, events [] }
    And results[2] is { status 'failed', commandId C3's id, error { code "INSUFFICIENT_FUNDS", message "balance 10, needs 50" } }
    And <after the failure>

    Examples:
      | option                | after the failure                                                                                    |
      | no options            | C4 is not dispatched, and results has no entry for it: its length is 3                               |
      | continueOnError false | C4 is not dispatched, and results has no entry for it: its length is 3                               |
      | continueOnError true  | C4 is dispatched, and results[3] is { status 'processed', commandId C4's id, events C4's EventRefs } |
