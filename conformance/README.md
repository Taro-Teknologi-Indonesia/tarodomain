# Conformance

Cucumber features that every TaroDomain port's bank example must pass, over HTTP. They test a running application end to end: the HTTP rules of §26.1, the pipelines, `TransferSaga`, the read model and the trace. The contract and replay cases (`cases/`) test the parts one by one; these test that the parts make a working application.

## Running

```
cd conformance
npm install
BASE_URL=http://localhost:8080 MODE=strong npm test
BASE_URL=http://localhost:8080 MODE=eventual npm test
```

- **`BASE_URL`**: where the bank example listens. Default `http://localhost:8080`.
- **`MODE`**: `strong` or `eventual`, the consistency the bank example was started with. It picks the scenarios tagged `@strong` or `@eventual`. Required.
- **Eventual checks** poll for up to 10 s, every 200 ms, until the read model, the trace or the saga catches up. In strong mode every check runs once: the answer comes after the commit. A step that says "right away" never polls.
- Scenarios without `@strong` or `@eventual` are the case list's cases (`cases/cases.json`), one scenario per case, tagged with its case ID. Every port implements them in its own test suite, and its build checks that each one has a test (`cases/README.md`); the runner skips them.
- `npm run check` type-checks the steps and dry-runs every scenario, with no server. CI runs it on every push.

Needs Node 20.6 or later. A run starts with `GET /health` and stops there if the example isn't up.

## What a port's bank example serves

A port runs its bank example with one consistency for every command, set when it starts (for example `TARODOMAIN_CONSISTENCY=strong`), and runs the features once per mode it supports.

### Endpoints

| Endpoint | Answer |
|---|---|
| `POST /commands/{name}` | Dispatches the command named in the path, with the JSON body as its fields. The answer is the `CommandDispatchResult` (§4.2) as JSON, `200`; an error is its `toHttpResponse()` (§22.3). Headers, as §26.1: `x-command-id` (the command's ID) and `x-request-id` (its `correlationId`, §28.2), each a UUID. |
| `GET /balances/{accountId}` | `200` with `{ "accountId", "balance", "status" }`, `status` `open` or `closed`, from the balance projection. `404` for an account it has no row for. |
| `GET /trace/{correlationId}` | `200` with `{ "correlationId", "events", "sagas" }`. `events`: every stored event of the correlation ID in position order, each `{ "eventId", "eventType", "streamId", "version", "causationId" }` (`loadByCorrelationId`, §3.2). `sagas`: every saga of the correlation ID, each `{ "sagaType", "sagaId", "status", "currentStep", "version" }`. Both empty for an unknown ID. |
| `GET /health` | As §26.4: `200` with `{ "status": "ok" }` when the database answers. |

### Commands and events

Amounts are integers. Every account is one `BankAccount` aggregate, its ID the `accountId`.

| Command | Fields | Does | Events |
|---|---|---|---|
| `OpenAccount` | `accountId`, `ownerId`, `initialDeposit` | Opens the account. An account that exists: `AGGREGATE_ALREADY_EXISTS`. | `AccountOpened` |
| `DepositMoney` | `accountId`, `amount` | Adds `amount`. | `MoneyDeposited` |
| `WithdrawMoney` | `accountId`, `amount` | Takes `amount` off. More than the balance: a domain error, `INSUFFICIENT_FUNDS` (400). | `MoneyWithdrawn` |
| `CloseAccount` | `accountId` | Closes the account. | `AccountClosed` |
| `TransferMoney` | `transferId`, `fromAccountId`, `toAccountId`, `amount` | Takes `amount` off the source account, as `WithdrawMoney` does. | `TransferDebited` |
| `CreditTransfer` | `transferId`, `toAccountId`, `amount` | Sent by `TransferSaga`. Adds `amount`, unless the account is closed. | `TransferCredited`, or `TransferCreditRejected` on a closed account |
| `RefundTransfer` | `transferId`, `fromAccountId`, `amount` | Sent by `TransferSaga`'s compensation. Adds `amount` back. | `TransferRefunded` |

`DepositMoney`, `WithdrawMoney` and `CloseAccount` on an account that doesn't exist: `AGGREGATE_NOT_FOUND`.

### TransferSaga

- **Starts** on `TransferDebited`: registers the compensation `refundDebit` (its factory returns `RefundTransfer` for the source account) and dispatches `CreditTransfer`.
- `steps = ["credit"]`; `stepOf` maps `TransferCredited` and `TransferCreditRejected` to `credit` (§13.1).
- **`completedWhen` `TransferCredited`**: the saga is `COMPLETED`.
- **`compensateWhen` `TransferCreditRejected`**: pops `refundDebit`, dispatches its `RefundTransfer`, and the saga ends `FAILED`.

So a transfer's trace is `TransferDebited, TransferCredited` with the saga `COMPLETED`, or `TransferDebited, TransferCreditRejected, TransferRefunded` with the saga `FAILED`.

### Balance projection

One row per account: `AccountOpened` sets the balance to `initialDeposit` and the status to `open`; `MoneyDeposited`, `TransferCredited` and `TransferRefunded` add; `MoneyWithdrawn` and `TransferDebited` subtract; `AccountClosed` sets `closed`. `TransferCreditRejected` changes nothing. Its updates are idempotent (§14.3).

## Features

| File | Checks |
|---|---|
| `bank.feature` | Open, deposit, withdraw, a rejected withdrawal, a transfer, a compensated transfer, and in strong mode a transfer done when the answer comes (P15, P18). |
| `repeat.feature` | A repeated `x-command-id` answers `200`, `duplicate` and the first result (P5). |
| `catch-up.feature` | Events committed out of order all reach the read model (P4). Eventual only. |
