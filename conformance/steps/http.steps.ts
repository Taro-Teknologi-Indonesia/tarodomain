// Step definitions for the conformance features. Everything goes through the
// bank example's HTTP API (conformance/README.md); nothing reads a database.
//
// Settings: BASE_URL (default http://localhost:8080) and MODE (strong or
// eventual). In eventual mode a check polls for up to 10 s until it holds;
// in strong mode it checks once, and a step that says "right away" never polls.

import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { BeforeAll, Given, Then, When, World, setDefaultTimeout, setWorldConstructor } from '@cucumber/cucumber';

const BASE_URL = (process.env.BASE_URL ?? 'http://localhost:8080').replace(/\/$/, '');
const MODE = process.env.MODE ?? 'strong';
const EVENTUALLY_MS = 10_000;
const POLL_MS = 200;

setDefaultTimeout(60_000);

// ------------------------------------------------------------------ HTTP

interface EventRef { eventId: string; eventType: string; streamId: string; version: number }
interface DispatchResult { status: 'processed' | 'duplicate'; commandId: string; events: EventRef[] }
interface Answer { status: number; body: any; correlationId: string }
interface TraceEvent { eventId: string; eventType: string; streamId: string; tenantId: string | null }
interface TraceSaga { sagaType: string; sagaId: string; status: string; tenantId: string | null }
interface Trace { correlationId: string; events: TraceEvent[]; sagas: TraceSaga[] }

interface SendOptions {
  commandId?: string;     // x-command-id
  tenant?: string;        // x-tenant-id; "" sends an empty header
}

async function send(command: string, body: object, options: SendOptions = {}): Promise<Answer> {
  const correlationId = randomUUID();
  const headers: Record<string, string> = {
    'content-type': 'application/json',
    'x-request-id': correlationId,
  };
  if (options.commandId !== undefined) headers['x-command-id'] = options.commandId;
  if (options.tenant !== undefined) headers['x-tenant-id'] = options.tenant;
  const res = await fetch(`${BASE_URL}/commands/${command}`, { method: 'POST', headers, body: JSON.stringify(body) });
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null, correlationId };
}

async function getJson(path: string): Promise<{ status: number; body: any }> {
  const res = await fetch(`${BASE_URL}${path}`);
  const text = await res.text();
  return { status: res.status, body: text ? JSON.parse(text) : null };
}

async function balance(accountId: string): Promise<{ balance: number; status: string } | null> {
  const r = await getJson(`/balances/${accountId}`);
  if (r.status === 404) return null;
  assert.equal(r.status, 200, `GET /balances/${accountId} answered ${r.status}`);
  return r.body;
}

async function trace(correlationId: string): Promise<Trace> {
  const r = await getJson(`/trace/${correlationId}`);
  assert.equal(r.status, 200, `GET /trace/${correlationId} answered ${r.status}`);
  return r.body;
}

// In eventual mode, retry the check until it passes or 10 s are up.
async function eventually(check: () => Promise<void>, poll = MODE === 'eventual'): Promise<void> {
  const deadline = Date.now() + (poll ? EVENTUALLY_MS : 0);
  for (;;) {
    try {
      return await check();
    } catch (e) {
      if (Date.now() >= deadline) throw e;
      await new Promise((r) => setTimeout(r, POLL_MS));
    }
  }
}

// ------------------------------------------------------------------ world

class BankWorld extends World {
  accounts = new Map<string, string>();      // name -> account ID, fresh per scenario
  commandIds = new Map<string, string>();    // label -> x-command-id
  firstAnswers = new Map<string, Answer>();  // label -> first answer sent with it
  last: Answer | null = null;
  batch: Answer[] = [];

  account(name: string): string {
    let id = this.accounts.get(name);
    if (!id) {
      id = randomUUID();
      this.accounts.set(name, id);
    }
    return id;
  }

  commandId(label: string): string {
    let id = this.commandIds.get(label);
    if (!id) {
      id = randomUUID();
      this.commandIds.set(label, id);
    }
    return id;
  }

  answer(): Answer {
    assert.ok(this.last, 'no command was sent');
    return this.last;
  }

  async record(answer: Answer, label?: string): Promise<Answer> {
    this.last = answer;
    if (label && !this.firstAnswers.has(label)) this.firstAnswers.set(label, answer);
    return answer;
  }
}

setWorldConstructor(BankWorld);

BeforeAll(async function () {
  const r = await getJson('/health');
  assert.equal(r.status, 200, `GET /health answered ${r.status}: is the bank example running at ${BASE_URL}?`);
});

// "acct-1" to "acct-10" -> acct-1, acct-2 ... acct-10
function range(first: string, last: string): string[] {
  const a = /^(.*?)(\d+)$/.exec(first);
  const b = /^(.*?)(\d+)$/.exec(last);
  assert.ok(a && b && a[1] === b[1], `"${first}" to "${last}" is not a numbered range`);
  const out: string[] = [];
  for (let i = Number(a[2]); i <= Number(b[2]); i++) out.push(`${a[1]}${i}`);
  return out;
}

function assertProcessed(answer: Answer, what: string) {
  assert.equal(answer.status, 200, `${what} answered ${answer.status}: ${JSON.stringify(answer.body)}`);
  assert.equal(answer.body?.status, 'processed', `${what}: ${JSON.stringify(answer.body)}`);
}

async function open(world: BankWorld, name: string, amount: number, tenant?: string): Promise<Answer> {
  return send('OpenAccount', { accountId: world.account(name), ownerId: name, initialDeposit: amount }, { tenant });
}

async function givenAccount(world: BankWorld, name: string, amount: number, tenant?: string) {
  assertProcessed(await open(world, name, amount, tenant), `OpenAccount for "${name}"`);
  const id = world.account(name);
  await eventually(async () => assert.equal((await balance(id))?.balance, amount));
}

function transfer(world: BankWorld, from: string, to: string, amount: number, tenant?: string): Promise<Answer> {
  return send('TransferMoney', {
    transferId: randomUUID(),
    fromAccountId: world.account(from),
    toAccountId: world.account(to),
    amount,
  }, { tenant });
}

async function onlySaga(correlationId: string): Promise<TraceSaga> {
  const t = await trace(correlationId);
  assert.equal(t.sagas.length, 1, `expected one saga in the trace, found ${t.sagas.length}`);
  return t.sagas[0];
}

// ------------------------------------------------------------------ given

Given('an account {string} with {int}', async function (this: BankWorld, name: string, amount: number) {
  await givenAccount(this, name, amount);
});

Given('an account {string} with {int} for tenant {string}', async function (this: BankWorld, name: string, amount: number, tenant: string) {
  await givenAccount(this, name, amount, tenant);
});

Given('a closed account {string}', async function (this: BankWorld, name: string) {
  await givenAccount(this, name, 0);
  const id = this.account(name);
  assertProcessed(await send('CloseAccount', { accountId: id }), `CloseAccount for "${name}"`);
  await eventually(async () => assert.equal((await balance(id))?.status, 'closed'));
});

Given('{int} accounts {string} to {string} with {int}', async function (this: BankWorld, count: number, first: string, last: string, amount: number) {
  const names = range(first, last);
  assert.equal(names.length, count);
  await Promise.all(names.map((n) => givenAccount(this, n, amount)));
});

// ------------------------------------------------------------------ when

When('{string} opens an account with {int}', async function (this: BankWorld, name: string, amount: number) {
  await this.record(await open(this, name, amount));
});

When('{string} opens an account with {int} for tenant {string}', async function (this: BankWorld, name: string, amount: number, tenant: string) {
  await this.record(await open(this, name, amount, tenant));
});

When('{string} deposits {int}', async function (this: BankWorld, name: string, amount: number) {
  await this.record(await send('DepositMoney', { accountId: this.account(name), amount }));
});

When('{string} deposits {int} with command ID {string}', async function (this: BankWorld, name: string, amount: number, label: string) {
  const answer = await send('DepositMoney', { accountId: this.account(name), amount }, { commandId: this.commandId(label) });
  await this.record(answer, label);
});

When('{string} deposits {int} with the raw command ID {string}', async function (this: BankWorld, name: string, amount: number, raw: string) {
  await this.record(await send('DepositMoney', { accountId: this.account(name), amount }, { commandId: raw }));
});

When('{string} withdraws {int}', async function (this: BankWorld, name: string, amount: number) {
  await this.record(await send('WithdrawMoney', { accountId: this.account(name), amount }));
});

When('{string} transfers {int} to {string}', async function (this: BankWorld, from: string, amount: number, to: string) {
  await this.record(await transfer(this, from, to, amount));
});

When('{string} transfers {int} to {string} for tenant {string}', async function (this: BankWorld, from: string, amount: number, to: string, tenant: string) {
  await this.record(await transfer(this, from, to, amount, tenant));
});

When('{int} deposits of {int} are sent at the same time, spread evenly over {string} to {string}', async function (this: BankWorld, count: number, amount: number, first: string, last: string) {
  const names = range(first, last);
  this.batch = await Promise.all(
    Array.from({ length: count }, (_, i) => send('DepositMoney', { accountId: this.account(names[i % names.length]), amount })),
  );
});

When('each of {string} to {string} transfers {int} to the next one, at the same time', async function (this: BankWorld, first: string, last: string, amount: number) {
  const names = range(first, last);
  this.batch = await Promise.all(names.map((n, i) => transfer(this, n, names[(i + 1) % names.length], amount)));
});

// ------------------------------------------------------------------ then: answers

Then('the answer is {int} with status {string}', function (this: BankWorld, status: number, result: string) {
  const a = this.answer();
  assert.equal(a.status, status, `answered ${a.status}: ${JSON.stringify(a.body)}`);
  assert.equal(a.body?.status, result, JSON.stringify(a.body));
});

Then('the answer is an error {int} with code {string}', function (this: BankWorld, status: number, code: string) {
  const a = this.answer();
  assert.equal(a.status, status, `answered ${a.status}: ${JSON.stringify(a.body)}`);
  assert.equal(a.body?.error?.code, code, JSON.stringify(a.body));
});

Then('the answer has the commandId and events of the first answer for {string}', function (this: BankWorld, label: string) {
  const first = this.firstAnswers.get(label);
  assert.ok(first, `nothing was sent with command ID "${label}"`);
  const a = this.answer();
  const firstBody = first.body as DispatchResult;
  const body = a.body as DispatchResult;
  assert.equal(body.commandId, this.commandId(label));
  assert.equal(body.commandId, firstBody.commandId);
  assert.deepEqual(body.events, firstBody.events);
});

Then('every answer is {int} with status {string}', function (this: BankWorld, status: number, result: string) {
  assert.ok(this.batch.length > 0, 'no commands were sent');
  for (const a of this.batch) {
    assert.equal(a.status, status, `answered ${a.status}: ${JSON.stringify(a.body)}`);
    assert.equal(a.body?.status, result, JSON.stringify(a.body));
  }
});

// ------------------------------------------------------------------ then: read model

Then('the balance of {string} is {int}', async function (this: BankWorld, name: string, amount: number) {
  const id = this.account(name);
  await eventually(async () => assert.equal((await balance(id))?.balance, amount, `balance of "${name}"`));
});

Then('right away the balance of {string} is {int}', async function (this: BankWorld, name: string, amount: number) {
  assert.equal((await balance(this.account(name)))?.balance, amount, `balance of "${name}"`);
});

Then('the balance of each of {string} to {string} is {int}', async function (this: BankWorld, first: string, last: string, amount: number) {
  for (const name of range(first, last)) {
    const id = this.account(name);
    await eventually(async () => assert.equal((await balance(id))?.balance, amount, `balance of "${name}"`));
  }
});

// ------------------------------------------------------------------ then: trace and sagas

Then('the saga of the last command is {string}', async function (this: BankWorld, status: string) {
  const { correlationId } = this.answer();
  await eventually(async () => assert.equal((await onlySaga(correlationId)).status, status));
});

Then('right away the saga of the last command is {string}', async function (this: BankWorld, status: string) {
  assert.equal((await onlySaga(this.answer().correlationId)).status, status);
});

Then('every saga of those commands is {string}', async function (this: BankWorld, status: string) {
  for (const a of this.batch) {
    await eventually(async () => assert.equal((await onlySaga(a.correlationId)).status, status));
  }
});

Then('the trace of the last command has events {string}', async function (this: BankWorld, list: string) {
  const want = list.split(',').map((s) => s.trim());
  const { correlationId } = this.answer();
  await eventually(async () => assert.deepEqual((await trace(correlationId)).events.map((e) => e.eventType), want));
});

Then('every event in the trace of the last command has tenant {string}', async function (this: BankWorld, tenant: string) {
  const t = await trace(this.answer().correlationId);
  assert.ok(t.events.length > 0, 'the trace has no events');
  for (const e of t.events) assert.equal(e.tenantId, tenant, `${e.eventType} ${e.eventId}`);
});

Then('every event in the trace of the last command has no tenant', async function (this: BankWorld) {
  const { correlationId } = this.answer();
  await eventually(async () => assert.ok((await trace(correlationId)).events.length > 0, 'the trace has no events'));
  for (const e of (await trace(correlationId)).events) assert.equal(e.tenantId, null, `${e.eventType} ${e.eventId}`);
});

Then('the saga of the last command has tenant {string}', async function (this: BankWorld, tenant: string) {
  assert.equal((await onlySaga(this.answer().correlationId)).tenantId, tenant);
});

Then('the saga of the last command has no tenant', async function (this: BankWorld) {
  assert.equal((await onlySaga(this.answer().correlationId)).tenantId, null);
});
