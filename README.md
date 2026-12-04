<img src="./tarodomain.png" alt="TaroDomain logo" width="300">

# tarodomain

> **This is the way to build scalable and beautiful systems.**

**TaroDomain Framework — Complete Design Specification**

Version 2.2.0 | Language & Platform Agnostic

## Table of Contents

1. [Architecture Overview](#1-architecture-overview)
2. [Core Domain Primitives](#2-core-domain-primitives)
3. [Event Sourcing Model](#3-event-sourcing-model)
4. [Command Model](#4-command-model)
5. [Aggregate Root](#5-aggregate-root)
6. [Repository Pattern](#6-repository-pattern)
7. [Event Store](#7-event-store)
8. [Snapshot Store](#8-snapshot-store)
9. [Saga Store](#9-saga-store)
10. [Event Bus & Dispatch](#10-event-bus--dispatch)
11. [Command Pipeline](#11-command-pipeline)
12. [Projection System](#12-projection-system)
13. [Process Manager (Saga) System](#13-process-manager-saga-system)
14. [Idempotency](#14-idempotency)
15. [Consistency Modes](#15-consistency-modes)
16. [Concurrency Control](#16-concurrency-control)
17. [Compensation Tracking](#17-compensation-tracking)
18. [Subscription & Catch-Up](#18-subscription--catch-up)
19. [Timeout Scheduling](#19-timeout-scheduling)
20. [Rebuild System](#20-rebuild-system)
21. [Dead Letter Queue](#21-dead-letter-queue)
22. [Error Hierarchy](#22-error-hierarchy)
23. [Dependency Injection](#23-dependency-injection)
24. [Provider Abstraction](#24-provider-abstraction)
25. [Builder DSL](#25-builder-dsl)
26. [Worker Entry Points](#26-worker-entry-points)
27. [Database Schema](#27-database-schema)
28. [Causation & Correlation](#28-causation--correlation)
29. [Validation](#29-validation)
30. [Glossary](#30-glossary)

---

## 1. Architecture Overview

### 1.1 Design Principles

| Principle | Implementation |
|---|---|
| **Event Sourcing** | Aggregates persist as append-only event sequences. State is reconstructed by replaying events. |
| **CQRS** | Commands (writes) and queries (reads) are separated. Projections build read-optimized models from events. |
| **DDD** | Aggregates, value objects, domain events, commands. No infrastructure concerns in domain code. |
| **OOP over functional** | Classes, inheritance, polymorphism. No decorators, no functional pipelines. |
| **Convention over configuration** | `on[EventName]`, `startsWhen[EventName]`, etc. — method name conventions for dispatch. |
| **Platform-agnostic** | Core framework has no cloud-specific code. Adapters implement platform-specific persistence. |
| **Dual consistency** | Strong (synchronous, transactional) or eventual (queue-based, async). Per-command override. |
| **Idempotent everywhere** | Commands, projections, and sagas are all idempotent via deduplication tables. |

### 1.2 Layered Architecture

```
┌───────────────────────────────────────────────────────────┐ ┌─────────────────┐
│                     Worker Entry Point                    │ │      Kernel     │
│  (HTTP fetch / Queue consumer / Cron scheduled)           │ │ (cross-cutting) │
├───────────────────────────────────────────────────────────┤ │                 │
│                    Framework (builder)                    │ │ Error hierarchy │
│  TaroDomain.builder(): wires the layers and routes        │ │      UUIDv7     │
│  each command to the strong or eventual pipeline          │ │   Backoff and   │
├──────────────────────┬────────────────────────────────────┤ │      jitter     │
│  Command Pipeline    │      Event Bus                     │ │     Context     │
│  (strong / eventual) │  (InMemory / Queue / Cron)         │ │     storage     │
│                      │  Contracts: EventBus, EventHandler │ │                 │
├──────────────────────┼──────────────────────┬─────────────┤ │                 │
│  Command Handler     │  Projection Handler  │ Saga Handler│ │                 │
│  (loads aggregate,   │  (updates read       │ (coordinates│ │                 │
│   executes, saves)   │   models)            │  multi-agg  │ │                 │
│                      │                      │  processes) │ │                 │
├──────────────────────┴──────────────────────┴─────────────┤ │                 │
│                    Domain Layer (pure)                    │ │                 │
│  AggregateRoot, DomainEvent, Command, ValueObject         │ │                 │
├───────────────────────────────────────────────────────────┤ │                 │
│                Persistence Layer (adapters)               │ │                 │
│  EventStore, SnapshotStore, SagaStore, Repository,        │ │                 │
│  idempotency stores, DeadLetterStore, UnitOfWork          │ │                 │
├───────────────────────────────────────────────────────────┤ │                 │
│                 Platform Layer (provider)                 │ │                 │
│  Cloudflare (D1/Queue/Cron) / PostgreSQL (SQS) / Local    │ │                 │
└───────────────────────────────────────────────────────────┘ └─────────────────┘
```

Layers are drawn in call order: a request enters at the top and reaches storage at the bottom. Source dependencies run in a different order (§1.3).

### 1.3 Layer Dependencies

An arrow `A ──▶ B` means A depends on B. A layer may depend on any layer below it in this diagram, never on one above it. A dashed arrow `┄┄▶` is a dependency on contracts (interfaces) only.

```
  ┌─────────────────────────────────────┐
  │          Worker Entry Point         │
  └──────────────────┬──────────────────┘
                     ▼
  ┌─────────────────────────────────────┐
  │         Framework (builder)         │  chooses the platform
  └──────────────────┬──────────────────┘
                     ▼
  ┌─────────────────────────────────────┐
  │         Platform (provider)         │  implements the Persistence
  └──────────────────┬──────────────────┘  and Event Bus contracts
                     ▼
  ┌──────────────────┬──────────────────┐
  │     Command      │    Event Bus     │
  │     Pipeline     │(implementations) │
  └──────────────────┴──────────────────┘
                     ▼
  ┌─────────────────────────────────────┐
  │     Command / Projection / Saga     │┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄╮
  │               Handlers              │                  ┆
  └──────────────────┬──────────────────┘                  ▼
                     ▼                        ┌────────────────────────┐
  ┌─────────────────────────────────────┐     │  Event Bus contracts   │
  │             Persistence             │┄┄┄┄▶│       EventBus,        │
  └──────────────────┬──────────────────┘     │      EventHandler      │
                     ▼                        └────────────────────────┘
  ┌─────────────────────────────────────┐                  │
  │            Domain (pure)            │◀─────────────────╯
  └──────────────────┬──────────────────┘
                     ▼
  ┌─────────────────────────────────────┐
  │                Kernel               │
  └─────────────────────────────────────┘
```

- **Domain** depends only on the Kernel. It never references persistence, buses or platforms.
- **Kernel** holds cross-cutting building blocks: the error hierarchy (§22), UUIDv7 generation (§2.1), backoff with jitter (§16.2, §21.3), and request-scoped context storage (§5.5). It depends on nothing, and every layer may use it.
- **Platform** is at the bottom of the call order but near the top of the dependency order. It implements the Persistence contracts, including `UnitOfWork` (§11.4), and `EventBus` (§10). Only the Framework chooses a platform (§24).
- **Event Bus contracts** (`EventBus`, `EventHandler`) belong to the Event Bus layer but depend only on the Domain. Handlers and Persistence may use these contracts, never the bus implementations: the Repository publishes through `EventBus` (§6.2), and projection and saga handlers implement `EventHandler` (§12.1, §13.3).

### 1.4 Data Flow

```
HTTP POST → Command → Pipeline → Handler → Aggregate.raise() → Event
                                                        │
                    ┌───────────────────────────────────┘
                    ▼
              EventStore.append  (durable)
                    │
                    ▼
              EventBus.publish  (dispatch)
                    │
          ┌─────────┼─────────┐
          ▼         ▼         ▼
     Projection    Saga    Integration
    (read model)  (coord)   (webhook)
```

---

## 2. Core Domain Primitives

### 2.1 DomainEvent

**Purpose:** Immutable record of something that happened in the domain.

**Properties:**

| Property | Type | Description |
|---|---|---|
| `id` | UUIDv7 (string) | Globally unique, time-ordered (sortable) |
| `eventName` | string | Event type name. Default: the class name. A class may declare its own (for minified builds); subclasses don't inherit it. |
| `eventVersion` | string | Schema version (semver). Default: `"1.0.0"`. Declared per class, like `eventName`. Used by upcasters. |
| `correlationId` | UUIDv7 | End-to-end trace ID. Inherited from command. |
| `causationId` | UUIDv7 \| null | ID of the command/event that caused this event. null = root. |
| `commandCausationId` | UUID \| null | For an event a command raised: that command's own `causationId`, the event (or null) that caused the command. Commands are not stored, so this is how a trace links an event to the event before its command (§28.3). Set from the `ExecutionContext` (§5.5); null outside a command. |
| `metadata` | Map<string, primitive> | Free-form metadata (userId, IP, etc.). Frozen. |
| `occurredAt` | DateTime | When the event was raised. |
| **Business fields** | user-defined | Declared as constructor parameters on subclass. |

**Rules:**

- Immutable. Frozen, with everything it holds, when it is raised (§5.2), rehydrated or published (§10). The base constructor can't freeze it, because subclass fields are assigned after it runs.
- `id` auto-generated as UUIDv7 if not provided.
- `correlationId` auto-generated if not provided (new trace root).
- `causationId` defaults to `null` (root command).
- A provided `id`, `correlationId` or non-null `causationId` must be a UUID (any version). Otherwise: `INVALID_EVENT_ID`, `INVALID_CORRELATION_ID` or `INVALID_CAUSATION_ID`.

**Serialization (`SerializedEvent`):**

| Field | Storage column |
|---|---|
| `event_id` | Primary key |
| `event_type` | `eventName` |
| `event_version` | `eventVersion` |
| `causation_id` | `causationId` (nullable) |
| `command_causation_id` | `commandCausationId` (nullable) |
| `correlation_id` | `correlationId` |
| `data` | JSON of business fields |
| `metadata` | JSON of metadata |
| `occurred_at` | ISO 8601 timestamp |

`data` and `metadata` are JSON values. Business fields go through JSON on serialization: dates become ISO strings, value objects become their `value`.

**Rehydration (`rehydrate(data, init)`):** Static method that constructs an event from stored data WITHOUT calling the constructor. Uses `Object.create(prototype)` + `Object.defineProperty` for each field. Preserves all validations. The result is frozen.

### 2.2 Command

**Purpose:** Immutable intent to change system state. Can be rejected.

**Properties:** Same envelope as DomainEvent (`id`, `correlationId`, `causationId`, `metadata`, `timestamp`), plus business fields. The defaults are the event's too: a fresh UUIDv7 `id`, a fresh `correlationId` (a new trace root) and `causationId` null.

**Difference from event:** Commands represent intent (future), events represent facts (past). Commands can be rejected; events cannot.

**Name:** `commandName`. Default: the class name, overridable per class like `eventName`. Used to find the class again when deserializing (§4.3).

**Validation:** As for events, with `INVALID_COMMAND_ID`, `INVALID_COMMAND_CORRELATION_ID` and `INVALID_COMMAND_CAUSATION_ID`.

**Immutable:** a command is frozen, with everything it holds, when it is dispatched (§4.2) or rehydrated, as an event is (§2.1).

**ID:** a fresh UUIDv7 when not provided, as for events, except for a command a saga creates. That command gets an ID derived from the saga type, the event the saga is handling, the command's index and the event's `occurredAt`, so handling the same event again, after a redelivery or a save conflict, makes the same IDs, and the command pipeline drops the resent commands as duplicates (§14.1, P2):

1. `name` = the UTF-8 bytes of `"<sagaType>/<eventId>/<index>"`. `eventId` is the event's `id` in lower-case canonical form; `index` is the command's 0-based position in the list the handler returns, in decimal.
2. `hash` = SHA-256(`name`).
3. Bytes 0–5 of the UUID: `event.occurredAt` as Unix milliseconds, 48-bit big-endian.
4. Bytes 6–15: `hash[0..9]`, then the version (the high nibble of byte 6 set to `7`) and the variant (the top two bits of byte 8 set to `10`).

The result is a valid UUIDv7 that sorts by the event's time. Every port derives the same ID from the same inputs. §13.1 says when the framework applies it.

Test vector: `sagaType = "TransferSaga"`, `eventId = "0190a5b2-7c3e-7000-8000-000000000001"`, `index = 0`, `occurredAt = 2026-01-01T00:00:00.000Z` → `019b76da-a800-7c31-920e-4dc7d8a061fd`.

**A compensating command** (one a compensation factory returns, §13.5) gets its ID from its stack entry, not from the event being handled (P8). Compensation pops one entry per save, and a resumed compensation is a new handling, so an ID from the event and an index counted within that handling would restart at 0 and collide with a command sent before. The same algorithm, with:

1. `name` = the UTF-8 bytes of `"<sagaType>/<sagaId>/compensate/<position>/<stepName>/<index>"`. `position` is the entry's 1-based place in the stack, counted from the oldest; `stepName` is the entry's name; `index` is the command's 0-based position in the list the entry's factory returns.
2. Bytes 0–5: the saga's `startedAt` as Unix milliseconds, in place of `event.occurredAt`.

The same entry always gives the same IDs, whichever event or run pops it, so a crash between dispatching an entry's commands and saving the pop resends them as duplicates.

Test vector: `sagaType = "TransferSaga"`, `sagaId = "0190a5b2-7c3e-7000-8000-0000000000aa"`, `position = 1`, `stepName = "refundWithdrawal"`, `index = 0`, `startedAt = 2026-01-01T00:00:00.000Z` → `019b76da-a800-72c5-bb95-a1ce0e8fb2dc`.

**A command that undoes a late step** on a `FAILED` saga (§13.2, P14) gets a third derivation. Such a command comes from no stack entry, so it names no position:

1. `name` = the UTF-8 bytes of `"<sagaType>/<sagaId>/late/<stepName>/<index>"`. `stepName` is the late step's name; `index` is the command's 0-based position in the list its factory returns.
2. Bytes 0–5: the saga's `startedAt` as Unix milliseconds.

The `late` segment keeps these IDs apart from every stack entry's, so no port has to count positions from 1 to stay clear of a real entry. A step finishes at most once, so its name is enough to tell its late undo from any other.

Test vector: the compensating command's inputs, with `late` in place of `compensate/1`: `"TransferSaga/0190a5b2-7c3e-7000-8000-0000000000aa/late/refundWithdrawal/0"`, `startedAt = 2026-01-01T00:00:00.000Z` → `019b76da-a800-76ae-bbae-7d0b71e24743`.

**Serialization (`SerializedCommand`):** `command_id`, `command_type`, `causation_id`, `correlation_id`, `data`, `metadata`, `timestamp` (ISO 8601). `rehydrate(data, init)` works as for events.

### 2.3 ValueObject\<T>

**Purpose:** Object defined by its value, not identity. Immutable.

**Properties:**

- `value: T` — the inner value. Deeply frozen.
- Structural equality (`equals(other)`): the same class, and deeply equal values.
- `hashCode()` — consistent with `equals()`.
- Optional `compareTo(other)` for ordered VOs. Unordered VOs throw `INCOMPARABLE_VALUE`.
- `validate(value)` hook — invariants checked at construction. Return `false` or throw a framework error to reject the value; `false` becomes `VALUE_OBJECT_INVALID`. Any other error becomes `VALUE_OBJECT_CONSTRUCTION_FAILED`.
- `with(mutator)` — functional update (returns new instance, validated).

### 2.4 AggregateId

**Purpose:** Typed UUID value object for aggregate identifiers.

**Extends:** `ValueObject<string>`.

**Factories:**

- `generate()` — fresh UUIDv7.
- `fromExisting(uuid)` — parse any valid UUID (any version).
- `fromUuidv7(uuid)` — parse, enforce v7 only: another version throws `VALUE_OBJECT_INVALID`.

Values are stored in lower case, so equality ignores case. An invalid UUID throws `VALUE_OBJECT_INVALID`.

**Subclassing:** Users create type-safe subclasses (`class AccountId extends AggregateId`) to prevent mixing IDs at compile time.

---

## 3. Event Sourcing Model

### 3.1 Event Store

**Purpose:** Append-only log of all domain events.

**Access patterns:**

1. Append events to a stream (with optimistic concurrency check).
2. Load events from a stream (by stream ID + from version).
3. Load all events globally, in position order (after a cursor's event).
4. Load by correlation ID (for tracing).
5. Load stream after a specific event ID, in position order (for subscription cursors).
6. Manage subscription cursors (create, read, advance, delete, list).

**Position** (P4): every event in the store has a `position`, an integer given only after the event's append has committed, and higher than every position given before it. Loaded events carry it. Global and catch-up reads (`loadAll`, `loadStreamAfterEvent`) order by position and read only events that have one. An event ID cannot order these reads: an event takes its UUIDv7 ID when it is raised (§2.1), and its append commits later, so two commands can take IDs in one order and commit in the other. A reader that had moved past the later ID would never read the event that committed after it. A position is given when the append commits, or after it, and never below a position a reader can already see, so an event that commits late still lands after the cursor.

- **Within a stream** the version orders events too, and positions agree with it: version `n + 1` commits after version `n` (§7.3), so it has the higher position.
- **How a store gives positions** is the provider's (§24.3, §24.4.1). Under one writer, the order is commit order (§24.3). A Sequencer gives each run's newly committed events the next positions, in the order they were inserted (§24.4.1): two appends that both committed before a run get positions in insert order, and one that commits after a run gets a position above every one that run gave. Either way, no event gets a position before its append commits, and never one below a position already given, which is what a reader needs. The order IDs were taken in never decides it.

**Stream ID conventions:**

- Per-aggregate: `"BankAccount-01909e3c-..."` (type + UUID).
- Category: `"BankAccount"` (all events of a type).
- Global: `"$all"` (all events).

### 3.2 EventStoreAdapter Interface

```
interface EventStoreAdapter:
  appendToStream(streamId, events[], expectedVersion) → AppendResult
  loadStream(streamId, fromVersion?, maxCount?) → SerializedEvent[]  // stream_version > fromVersion (default 0), in version order
  loadStreamAfterEvent(streamId, afterEventId?, maxCount?) → SerializedEvent[]  // position > afterEventId's
  loadStreamAfterPosition(streamId, position, maxCount?) → SerializedEvent[]  // position > position; for catch-up (§18.1)
  loadAll(fromEventId?, maxCount?) → SerializedEvent[]  // position > fromEventId's, ordered by position
  loadAllAfterPosition(position, maxCount?) → SerializedEvent[]  // position > position, ordered by position; for catch-up (§18.1)
  loadByCorrelationId(correlationId) → SerializedEvent[]
  loadByIds(eventIds[]) → SerializedEvent[]  // in the order given, IDs not in the store left out; for the wake-up bus (§24.4.3)
  streamExists(streamId) → boolean
  getStreamVersion(streamId) → int  // 0 for a stream with no events
  getStreamMetadata(streamId) → StreamMetadata | null
  deleteStream(streamId) → void
  subscribe(name, options?) → Subscription
  getSubscription(name) → Subscription | null
  ackSubscription(name, lastSeenEventId) → void
  deleteSubscription(name) → void
  listSubscriptions() → Subscription[]
```

```
AppendResult: { streamId, version, events: EventRef[] }   // version: the stream's version after the append; events in append order (EventRef, §4.2)
```

- **Every from or after argument is exclusive**: a read returns the events after it. `loadStream(id, 3)` returns version 4 on, and `loadStream(id)` the whole stream, which is how a repository loads the events after its snapshot's version (§6.2).
- **An `afterEventId` or `fromEventId` not in the store** throws `EVENT_LOAD_FAILED`, with the ID in its context. A read never treats an unknown event as the start of the stream.
- **`maxCount`** limits a read to the first `maxCount` events it would return. Without it a read returns every event.

### 3.3 EventStore Wrapper

Wraps `EventStoreAdapter` and handles:

- **Serialization:** `DomainEvent` → `SerializedEvent` (via `event.serialize()`).
- **Deserialization:** `SerializedEvent` → `DomainEvent` (via `EventRegistry.deserialize()`).
- **Upcasters:** Transform old event versions to current version before deserialization.

### 3.4 EventRegistry

Maps `(eventType, version)` → factory function. Handles:

- `register(eventClass, { version, factory? })` — register an event type.
- `registerUpcaster(eventType, fromVersion, toVersion, upcasterFn)` — register a version transform.
- `deserialize(serialized)` — apply upcasters → call factory → return typed event. An event type not registered throws `UNKNOWN_EVENT_TYPE`; a registered type whose stored version is not registered and has no upcasters leading to a registered version throws `EVENT_VERSION_MISMATCH`.
- `knows(eventType, version?)` — check if registered. Without a version: true when any version of the type is registered. With one: true when that version is registered, or upcasters lead from it to a registered version.

**Upcaster pipeline:** Events stored as v1.0.0. Latest registered is v1.2.0.
Chain: v1.0.0 →(upcasterA)→ v1.1.0 →(upcasterB)→ v1.2.0. Applied on read.

---

## 4. Command Model

### 4.1 CommandHandler\<C, A>

**Generic params:**

- `C` — command type.
- `A` — aggregate root type.

**Constructor:** `(repo: Repository<A>, eventBus: EventBus)`. Additional dependencies via subclass constructor.

**Abstract:**

- `aggregateType: new(id) => A` — the aggregate class (for DI resolution).
- `handle(command: C): Promise<void>` — execute the command.

**Helper methods (protected):**

- `load(id): Promise<A>` — delegate to repo.
- `loadOrNull(id): Promise<A | null>` — check exists first.
- `save(aggregate): Promise<void>` — delegate to repo.
- `exists(id): Promise<boolean>` — delegate to repo.

**Validation:** Done inside the handler before calling aggregate methods. Throw domain errors for violations.

### 4.2 CommandDispatcher

Resolves handlers by command class and dispatches.

```
interface CommandDispatcher:
  resolve(command) → CommandHandler  // throws if not registered
  dispatch(command) → CommandDispatchResult
  dispatchAll(commands[], { continueOnError? }) → BatchDispatchResult
  canDispatch(command) → boolean
```

`dispatchAll` dispatches the commands one by one, in order, each through its own pipeline run (its own unit of work and retries). It never throws for a command that fails: the failure is an entry of the result. With `continueOnError` false (the default) it stops after the first failure, and the commands after it are not dispatched and have no entry; with true it dispatches every command.

```
BatchDispatchResult: { results: (CommandDispatchResult | { status: 'failed', commandId, error: { code, message } })[] }   // in command order
```

```
CommandDispatchResult: { status: 'processed' | 'duplicate', commandId, events: EventRef[] }
EventRef: { eventId, eventType, streamId, version }   // version: the event's version in its stream
```

- `processed`: this dispatch ran the handler; `events` are the events it appended, in order.
- `duplicate`: the command ID was already processed (§14.1). The handler did not run, and `events` are the ones the first run appended, read from its stored result (P5). A command a saga resends after a redelivery (§13.3) gets this answer too, and the saga carries on.

### 4.3 CommandRegistry

Maps command classes to handlers. Also maps command type names to classes (for deserialization from queue messages).

---

## 5. Aggregate Root

### 5.1 AggregateRoot\<TId>

**Properties:**

| Property | Type | Visibility | Description |
|---|---|---|---|
| `id` | TId | public readonly | Aggregate identifier |
| `version` | int | public get | Current version (incremented per event applied) |
| `committedVersion` | int | public get | `version - uncommittedCount` (for optimistic concurrency) |
| `hasUncommittedChanges` | boolean | public get | True if uncommitted events exist |

**Core methods:**

| Method | Visibility | Description |
|---|---|---|
| `raise(event)` | protected | Apply event to state + queue for persistence. Enriches with execution context if set. |
| `loadFromHistory(events[], snapshotVersion?)` | public | Replay events from store. Does NOT queue. With `snapshotVersion`, the version is set to it first; each event then adds 1. |
| `getUncommittedChanges()` | public | Return copy of uncommitted events. |
| `markChangesAsCommitted()` | public | Clear uncommitted buffer. |
| `toSnapshot()` | public | Extract business state for snapshot. |
| `restoreSnapshot(data, version)` | public | Restore state from snapshot. |
| `_setExecutionContext(ctx)` | internal | Set correlation/causation IDs for event enrichment. |
| `_clearExecutionContext()` | internal | Clear after save. |

### 5.2 Event Application

**`raise(event)` flow:**

1. If execution context is set → enrich event with `correlationId` and `causationId`. The aggregate's own context (set by the repository on load) comes first; an aggregate without one, such as a new aggregate from a static factory, uses the ambient `ExecutionContext` (§5.5).
2. Call `applyEvent(enrichedEvent)` → find `on[EventName]` method → call it → increment version.
3. Push enriched event to uncommitted buffer.

If the handler throws, nothing changes: the version stays, and the event is not queued. The error reaches `raise`'s caller unchanged.

**`applyEvent(event)` flow:**

1. Find method: `this["on" + event.eventName]`.
2. If not found → call `onUnknownEvent(event)` (default: throw `MissingEventHandlerError`).
3. If found → call handler.
4. Increment `#version`. An event that an overridden `onUnknownEvent()` accepts still counts, so the version keeps matching the stream.

### 5.3 Constructor Rules

- Constructor takes only `id` (and optionally initializes field defaults).
- Constructor MUST NOT raise events (it's reused for rehydration).
- Static factory methods (e.g., `BankAccount.open(id, ownerId)`) create instances and call `raise()`.
- The framework constructs instances via `new AggregateType(id)` for rehydration.

### 5.4 Snapshot Support

**`toSnapshot()`:**

- Extract all own enumerable properties except `id`.
- `#version` and `#uncommitted` are private (excluded automatically).
- Override `toSnapshotState()` for `#private` fields. Its result is stored under the reserved key `"#private"`.
- Returns `{ data, version }`. `data` goes through JSON, so it matches what any store returns: dates become strings and value objects their `value`. Restore such fields in `restoreSnapshotState()`.

**`restoreSnapshot(data, version)`:**

- `Object.assign(this, data)` for public fields (never `id` or `"#private"`).
- Override `restoreSnapshotState(data)` for `#private` fields. It receives what `toSnapshotState()` returned.
- Set `#version = version`, clear `#uncommitted`.

### 5.5 Execution Context

Links events to commands via tracing IDs. The pipeline runs `handle()` inside `ExecutionContext.run` (§11.1), so the context is set for the handler, and the enclosing context is back after it.

```
ExecutionContext.run({ correlationId: command.correlationId, causationId: command.id, commandCausationId: command.causationId }, () => handler.handle(command))
// → repo.load() sets context on aggregate instance
// → aggregate.raise() enriches events with context
// → repo.save() appends enriched events
// → the enclosing context is back, whether handle returned or threw

ExecutionContext.set(context) / ExecutionContext.clear()  // unscoped, for code outside a pipeline such as a test; a pipeline never calls them
```

Its IDs must be UUIDs: `correlationId` (`INVALID_CORRELATION_ID`), and `causationId` and a non-null `commandCausationId` (`INVALID_CAUSATION_ID`). `run` brings the enclosing context back whether `work` returned or threw, so a failed dispatch never leaves its context for the next one, and a nested dispatch leaves the outer command's context as it was. A pipeline that cleared the context instead would leave a saga's outer command without one after its nested command.

**Storage:** The context lives in the Kernel's request-scoped context storage, never in a plain module-level variable. The storage is pluggable:

- `run(work)` opens a scope that starts as a copy of the enclosing one. Values set inside it are visible to `work` and everything it awaits, and are gone when it ends. A nested dispatch, such as a command a saga dispatches, therefore leaves the outer context intact.
- The default is one process-wide stack of scopes. It is correct for sequential processing, as on a Cloudflare Worker. Concurrent requests in one process see each other's values while they overlap.
- Runtimes with async-local storage (Node's `AsyncLocalStorage`, Workers with `nodejs_compat`) should install it, so concurrent requests never share a context.

Providers whose `UnitOfWork` defers writes keep the active unit of work in the same storage (§11.4), so two concurrent requests never share a transaction. A nested scope inherits the active unit of work rather than replacing it: like the other values, it starts as the enclosing scope's, so a nested dispatch, which runs in a scope of its own, finds the outer command's unit of work active and joins it (§11.1, P15).

---

## 6. Repository Pattern

### 6.1 Repository\<T> Interface

```
interface Repository<T extends AggregateRoot>:
  load(id) → T              // throws if not found
  save(aggregate) → void    // append events + publish + mark committed
  exists(id) → boolean     // event-sourced: the stream has an event or a snapshot is stored
```

### 6.2 EventSourcedRepository\<T> (framework-provided)

**Constructor:** `(eventStore, eventBus, snapshotStore?, factory, aggregateType, snapshotEvery)`

**Load flow:**

1. Try `snapshotStore.loadLatest(id, type)` — non-critical (fallback to full replay on failure).
2. `factory(id)` — create empty aggregate.
3. If snapshot: `aggregate.restoreSnapshot(data, version)`.
4. `eventStore.loadStream(streamId, fromVersion)` — events after snapshot.
5. `aggregate.loadFromHistory(events, snapshotVersion)`.
6. If no snapshot AND no events → throw `AggregateNotFoundError`.
7. Set execution context if available.

**Save flow:**

1. `changes = aggregate.getUncommittedChanges()`.
2. If empty → return.
3. `eventStore.appendToStream(streamId, changes, aggregate.committedVersion)`.
4. `eventBus.publishAll(changes)`.
5. `aggregate.markChangesAsCommitted()`.
6. If `newVersion % snapshotEvery == 0` → `snapshotStore.save(...)` (non-critical).
7. `aggregate._clearExecutionContext()`, also when step 2 returned early and when a step threw, so a later `raise` on the instance outside a pipeline takes the ambient context (§5.2), not the last command's.

### 6.3 StateRepository\<T> (user-implemented)

User implements for state-only persistence mode. NO generic implementation — each aggregate gets its own dedicated table.

Base class `StateRepository<T>` provides:

- `save(aggregate)` — calls user's `saveState()` + `eventBus.publishAll(events)` + `markChangesAsCommitted()`.
- `loadOrNull(id)` — helper.
- User implements: `load(id)`, `saveState(aggregate)`, `exists(id)`.

**State extraction:** Use `aggregate.toSnapshot()` → `{ data, version }`.
**State restoration:** Use `aggregate.restoreSnapshot(data, version)`.

---

## 7. Event Store

### 7.1 Serialization Boundary

`EventStore` wraps `EventStoreAdapter`:

- `appendToStream(streamId, events: DomainEvent[], expectedVersion)` → serialize → delegate to adapter.
- `loadStream(streamId, fromVersion)` → deserialize via `EventRegistry` → return `DomainEvent[]`.

### 7.2 Append Atomicity

| Platform | Mechanism | Limit |
|---|---|---|
| D1 (SQLite) | `db.batch(stmts)` — all-or-nothing | ~1000 statements |
| DynamoDB | `TransactWriteItems` — conditional writes | 25 items per transaction |
| InMemory | Synchronous (single-threaded) | Unlimited |

For DynamoDB, events > 12 per append (1 stream + 2N items) exceed the 25-item limit — split into multiple transactions (non-atomic, documented limitation).

### 7.3 Optimistic Concurrency

**At adapter level:** `appendToStream` checks `expectedVersion === streamVersion` before appending.

**At SQL level:** `UPDATE streams SET version = ?, updated_at = ? WHERE stream_id = ? AND version = ?` — 0 rows affected = conflict. A new stream is `INSERT INTO streams`, where a primary-key violation is the conflict. The `events` key `(stream_id, stream_version)` rejects a stale append as well (§27.1).

**At DynamoDB level:** `ConditionExpression: 'stream_version = :expected'` — `TransactionCanceledException` = conflict.

On conflict → throw `OptimisticConcurrencyError` (category: `concurrency`, retryable: `true`).

---

## 8. Snapshot Store

### 8.1 SnapshotStoreAdapter Interface

```
interface SnapshotStoreAdapter:
  save(input: SnapshotInput) → void           // idempotent upsert
  loadLatest(sourceUuid, sourceType) → Snapshot | null
  loadAtVersion(sourceUuid, sourceType, version) → Snapshot | null
  list(sourceUuid, sourceType, options?) → Snapshot[]  // newest first (source_version descending)
  deleteAll(sourceUuid, sourceType) → void
  deleteBefore(sourceUuid, sourceType, version) → int  // count deleted
  count(sourceUuid, sourceType) → int
```

**Lists.** Every store's list method (`list` here and in §14.1 and §21.1, and `loadByStatus` in §9.1) takes `options: { maxCount?, offset? }`: it skips `offset` rows (default 0) and returns at most `maxCount` (default 100), in the order its comment names. `loadTimedOut` takes `maxCount` (default 100) and no `offset`: its caller handles what it reads, and the next query starts from the oldest again.

### 8.2 Snapshot Types

```
SnapshotInput: { sourceUuid, sourceVersion, sourceType, data, metadata? }
Snapshot: SnapshotInput + { createdAt }
```

**Primary key:** `(source_uuid, source_type, source_version)`, from revision 4 (§27.4). Every read is by `sourceUuid` and `sourceType`, so two aggregate types that share a UUID keep separate snapshots. Before revision 4 the key was `(source_uuid, source_version)`, and the second type's save overwrote the first's.

---

## 9. Saga Store

### 9.1 SagaStoreAdapter Interface

```
interface SagaStoreAdapter:
  save(input: SagaSaveInput, expectedVersion) → void  // versioned: 0 for a new saga
  load(sagaType, sagaId) → SagaRecord | null
  loadByCorrelationId(sagaType, correlationId) → SagaRecord | null  // sagaId = correlationId
  complete(sagaType, sagaId) → void                // partial update, bumps version, idempotent
  fail(sagaType, sagaId, reason, expectedVersion?) → void  // partial update, bumps version, idempotent; versioned when expectedVersion is given
  loadByStatus(status, options?) → SagaRecord[]   // ordered by updated_at ASC; options { sagaType?, maxCount?, offset? }
  loadTimedOut(beforeTime, options?) → SagaRecord[]  // status IN (RUNNING, COMPENSATING), updated_at < beforeTime, oldest first; options { sagaType?, maxCount? }
  delete(sagaType, sagaId) → void
  count(sagaType?, status?) → int
```

**Versioned save.** `save` writes only if the stored version equals `expectedVersion`. A saga with no row has version 0, so a new saga is saved with `expectedVersion = 0`, and a successful save stores `expectedVersion + 1`. A different stored version (including a row that already exists when `expectedVersion = 0`) is a conflict: nothing is written, and `save` throws `OptimisticConcurrencyError` (code `OPTIMISTIC_CONCURRENCY`, category `concurrency`, retryable) with `sagaType`, `sagaId`, `expectedVersion` and `actualVersion` in its context. Last-writer-wins upserts are not allowed: two runs that load the same saga and both save would lose one run's transition (P1).

- **At SQL level:** a new saga is `INSERT INTO sagas (..., version) VALUES (..., 1)`, and a primary-key violation is a conflict. An existing saga is `UPDATE sagas SET ..., version = version + 1 WHERE saga_type = ? AND saga_id = ? AND version = ?`, and 0 rows affected is a conflict.
- **`complete` and `fail`** set the status (and `completedAt` or `failureReason`) and bump the version by 1, so a run that loaded the saga before them conflicts on its next save. On a saga that already has that status they change nothing. On a saga with the other terminal status they change nothing and throw `SagaAlreadyCompletedError`, and on one that isn't stored, `SagaNotStartedError`. `fail` with `expectedVersion` checks the version first.
- **`fail` with `expectedVersion`** writes only if the stored version equals it, like `save`, and otherwise throws the same `OptimisticConcurrencyError`. The timeout scheduler uses it (§19.1, P11).

### 9.2 Saga Record

```
SagaSaveInput: { sagaId, sagaType, correlationId, state, status, currentStep, compensations, failureReason? }
SagaRecord: SagaSaveInput + { version, startedAt, updatedAt, completedAt? }   // startedAt: set by the first save, never changed by a later save, complete or fail; the compensating and late-step IDs derive from it (§2.2)
```

`currentStep` is the last step whose outcome the saga saved (§13.1), so a handler loading the saga can tell an early event from one it can handle (§13.3, P9). The save that finishes an event sets it to `stepOf(event)` when a `continueWhen` or `completedWhen` handler handled that event on a `RUNNING` saga. The starting event, a `compensateWhen` event and a late step (§13.2) leave it as it was.

`failureReason` is set when compensation begins, by the save that makes the saga `COMPENSATING`: the `eventName` of the `compensateWhen` event, or `timeout` for a `SagaTimeout`. The saga keeps it when compensation makes it `FAILED`. `fail` always writes the reason it is given, replacing one set when compensation began: a saga given up on (§19.1) has `compensation-stuck`. A saga whose stack is empty goes straight to `FAILED` with that reason: after a `compensateWhen` event, in the one save that finishes it; after a `SagaTimeout` on a `RUNNING` saga, in the save after the claim, since the claim (§19.1, P12) is always saved first, and a saga failed without compensating has the reason `fail` was given (§19.1).

`compensations` is the compensation stack (§13.5, P7): a JSON array of step names, oldest first, in its own column, `sagas.compensations`, not inside `state`. The framework owns it and user state never holds it. An empty stack is `[]`.

`updatedAt` is set to the current time by every `save`, `complete` and `fail` that writes; `startedAt` only by the first save.

`version` is the saga row's version: 1 after the first save, and 1 higher after every `save`, `complete` and `fail`. A caller passes the `version` it loaded as `expectedVersion` to its next `save` (§9.1).

**Primary key:** `(saga_type, saga_id)`.
`saga_id` = `correlation_id` from the starting event.

---

## 10. Event Bus & Dispatch

### 10.1 EventBus Interface

```
interface EventBus:
  readonly name: string
  publishAll(events: DomainEvent[]) → void
  publish(event: DomainEvent) → void  // convenience: publishAll([event])
```

### 10.2 EventHandler Interface

```
interface EventHandler:
  readonly name: string
  handle(event: DomainEvent) → void  // idempotent — may be called multiple times
```

### 10.3 Implementations

| Implementation | Use Case | Behavior |
|---|---|---|
| **InMemoryEventBus** | Strong consistency | Synchronous dispatch. Fail-fast (throws on first handler error). |
| **CloudflareQueueEventBus** | Eventual (CF) | `queue.sendBatch()` — enqueues SerializedEvent messages. Chunked at 100. |
| **SqsWakeUpBus** | Eventual (PostgreSQL) | SQS FIFO, after the commit: one `WakeUp` per correlation ID, holding event IDs, never the events (§24.4.3). |
| **CronDispatcher** | Safety net | Pull-based. Reads events from event store that weren't dispatched (subscription cursor lag). |

### 10.4 InMemoryEventBus (Strong Consistency)

Implements `SubscribableEventBus`:

- `subscribe(handler)` — register handler (prevents duplicates by name: a second handler with a name already subscribed is ignored, without an error, and the first stays).
- `unsubscribe(handler)` — unregister.
- `publishAll(events)` — fail-fast: throws `EventHandlerError` on first failure.
- `publishAllWithResults(events)` — continue-on-error: collects all results, doesn't throw.

### 10.5 Queue Consumer (Eventual)

Separate worker that consumes from the queue:

1. Receive `MessageBatch<SerializedEvent>`.
2. For each message: `EventRegistry.deserialize(body)` → `DomainEvent`. A body that doesn't deserialize (`SERIALIZATION_ERROR` when it is not a JSON object; `UNKNOWN_EVENT_TYPE` when its `event_type` is missing or not registered; `EVENT_VERSION_MISMATCH`, §3.4) goes to step 5 as a failure, with `handlerName` `$consumer`, the body's `event_id` (a fresh UUIDv7 when it has no valid one), its `event_type` (`''` when it has none) and the raw body as `payload`.
3. `inMemoryEventBus.publish(event)` — dispatch to projections/sagas.
4. `message.ack()` — success.
5. On failure: the `DeadLetterWriter` decides (§21.2), given the error and `message.attempts`. `retry` → `message.retry({ delaySeconds })`, with the consumer's `retryDelaySeconds` (default 30); `dead-lettered` → `ack()`. A message is never left unacked and unretried: on Cloudflare Queues that counts as delivered.

**Early saga events** (P19) are retried here until the saga type's `earlyEventWindow` has passed since the event's `occurredAt`, then dead-lettered (§13.3). Two settings must agree with it:

- the window must be longer than a crashed handling of the step before takes to be redelivered: the visibility timeout or retry delay, times the retries a transient failure may need, or the event is dead-lettered while the step it waits for is still on its way;
- the queue's own retry limit and delay must last the window, or the platform drops the message first, unhandled and not dead-lettered by the framework. On Cloudflare Queues that is `max_retries` times `retry_delay` (and the `delaySeconds` the consumer passes); on SQS, the redrive policy's `maxReceiveCount` times the visibility timeout.

---

## 11. Command Pipeline

### 11.1 StrongConsistencyPipeline

**Flow:**

1. `ConcurrencyChecker.withRetry()` — retry on `OptimisticConcurrencyError`.
2. Inside retry:
   1. Idempotency check: `commandIdempotency.exists(commandId)`; a processed command is a repeat (§14.1), and nothing below runs.
   2. `UnitOfWork.begin()` — start transaction.
   3. `ExecutionContext.run({ correlationId, causationId, commandCausationId }, …)` opens the command's scope (§5.5); step 4 runs inside it.
   4. `handler.handle(command)` — load aggregate, execute, save.
      - `repo.save()` → `eventStore.appendToStream()` (collected by `TransactionalDB`).
      - `eventBus.publishAll()` (`InMemoryEventBus` — synchronous, collected by `TransactionalDB`).
   5. The scope ends: the enclosing context is back, whether the handler returned or threw.
   6. Mark: the `processed_commands` row for the command, collected by the unit of work (§14.1, P17).
   7. `UnitOfWork.commit()` — all writes atomic.
   8. On failure: `UnitOfWork.rollback()` — discard all writes.

**A nested command** (P15): a command dispatched while a unit of work is active, such as a command a saga dispatches from inside a strong command's `publishAll`, joins that unit of work, whichever pipeline it is routed to. Its pipeline runs its steps without the begin, the commit and the rollback (here steps 2.1 and 2.3–2.6). Its events, its mark and everything its own `publishAll` writes commit with the outer command's writes, or not at all. A nested command routed to the eventual pipeline doesn't publish its events in process: the outermost pipeline enqueues them with its own after its commit, as step 8 of §11.2 does, and a lost enqueue is caught up (§18.3). A nested pipeline that began a unit of work of its own would commit its command before the outer one, and a rolled-back outer attempt would leave the nested command's events in the store.

**No retry in place** (P16): inside an active unit of work nothing is retried in place. A conflict in a nested command, or in a saga's versioned save (§13.3), is thrown up to the outermost `withRetry`, the one that began the unit of work, which rolls the whole attempt back and runs it again from step 2.1. A nested pipeline that rolled back and retried alone would discard the writes it shares with the outer command, and the outer command would then commit the rest.

**The mark is in the unit of work** (P17): a nested command's mark is written in the unit of work its events are in, so a rolled-back attempt leaves no mark, and the retried attempt runs the command again under the same derived ID (§2.2). A mark written outside it would stay after the rollback, and the retried attempt would skip the command as a repeat: the saga step would run zero times. The outermost command's mark is written the same way.

### 11.2 EventualConsistencyPipeline

**Flow:**

1. `ConcurrencyChecker.withRetry()`.
2. Inside retry:
   1. Idempotency check: `commandIdempotency.exists(commandId)`; a processed command is a repeat, and nothing below runs.
   2. `UnitOfWork.begin()`.
   3. `ExecutionContext.run(…)` opens the command's scope, as in §11.1.
   4. `handler.handle(command)`.
      - `repo.save()` → `eventStore.appendToStream()` (collected by the unit of work).
      - `eventBus.publishAll()` (`QueueEventBus`): while a unit of work is active the events are held, not enqueued.
   5. The scope ends, as in §11.1.
   6. Mark: the `processed_commands` row for the command (§14.1), collected by the unit of work.
   7. `UnitOfWork.commit()`: the events and the mark are one atomic write (a transaction, or one D1 batch).
   8. After the commit: enqueue the held events.
   9. On failure before the commit: `UnitOfWork.rollback()`, and the held events are dropped.

**The append and the mark are one write** (P3). If they were two writes, a run that crashed after the append and before the mark would leave events and no mark, and the client's retry, with the same command ID, would pass the check and append the events again. In one write a crash leaves both or neither. Two runs of the same command that both pass the check race on `processed_commands`' primary key: the second commit fails on the key, writes nothing, and the run treats the command as a repeat, as the check in step 2.1 does.

**Publish after commit.** The bus never publishes an event that did not commit, so a rolled-back attempt, or one that lost the race on the mark, sends nothing. If the enqueue in step 8 fails, or the run dies before it, the events are in the store and the cron dispatcher catches up (§18.3). A failed enqueue is logged, not thrown: the dispatch answers `processed` with the committed events, since the command took effect and a client's retry would only be a duplicate.

The unit of work here holds the append and the mark only: projections and sagas run later, in the queue consumer (§10.5), each with its own idempotency (§14.2).

### 11.3 Per-Command Consistency Override

```
Framework.dispatch(command):
  consistency = commandOverrides.get(command.class) ?? defaultConsistency
  pipeline = consistency == 'strong' ? strongPipeline : eventualPipeline
  return pipeline.dispatch(command)
```

**Two repos per aggregate:**

- `strongRepo` → `InMemoryEventBus` (synchronous dispatch)
- `eventualRepo` → `CloudflareQueueEventBus` (enqueue)

**Two event buses:**

- `strongEventBus` — projections + sagas registered (synchronous within transaction)
- `eventualEventBus` — just enqueues to queue

Projections/sagas registered on `strongEventBus` only — the queue consumer worker has its own `InMemoryEventBus`.

### 11.4 UnitOfWork

Part of the Persistence layer (§1.2): the transaction boundary over the stores. A provider offers a unit of work in both modes, and both pipelines begin, commit and roll it back:

- **Strong** (§11.1): everything the command writes, its events and the projections and sagas the in-memory bus runs, and every command they dispatch.
- **Nested** (P15): `begin()` while a unit of work is active is not a new unit of work. The pipeline that finds one active joins it and leaves `commit()` and `rollback()` to the pipeline that began it. Only the outermost pipeline begins, commits and rolls back.
- **Eventual** (§11.2): the append and the `processed_commands` mark only (P3). Nothing else joins it, and the queue bus holds its events until the commit.

```
interface UnitOfWork:
  begin() → void
  commit() → void   // execute all collected writes atomically
  rollback() → void  // discard all collected writes
  isActive → boolean
  execute(work) → T  // convenience: begin → work → commit/rollback; inside an active unit it joins it, runs work, and leaves commit and rollback to the unit's owner
```

**TransactionalDatabase (D1):** Proxy that collects writes (`prepare().run()` → collected, `prepare().all()` → immediate read, `batch()` → collected). On `commit()`, all collected statements executed in one `db.batch()`.

**A read sees the unit's own writes** (P18). Inside a unit of work, a load returns what the unit has written, not only what is committed. A saga handler run nested in the same unit (§13.3) loads the saga that an outer handler saved a moment before, and must see that save.

- **A transaction** (PostgreSQL, SQLite, in-memory) already does: reads in a transaction see its own uncommitted writes.
- **On D1** the writes wait in one batch until the commit, and an immediate read goes to the database. So the unit of work keeps each saga row it holds, the row as its last collected save left it, and `sagaStore.load` reads that row before the database. The next save expects the held row's version, which is the version the earlier statement in the batch will have written by the time this one runs.

### 11.5 ConcurrencyChecker

```
class ConcurrencyChecker:
  assert(expected, actual, streamId)  // throws OptimisticConcurrencyError on mismatch
  withRetry(operation) → T  // retries on OptimisticConcurrencyError (exponential backoff + jitter)
  computeDelay(attempt) → int  // attempt counts from 0: min(initialMs * multiplier^attempt, maxMs), then ±10% jitter
```

Defaults: `maxRetries` 3, `initialMs` 10, `multiplier` 2, `maxMs` 1000: 10ms → 20ms → 40ms backoff, ±10% jitter.

**Inside an active unit of work** (P16), `withRetry` runs `operation` once and rethrows a conflict unchanged: it retries only when it is outside every unit of work, or began the active one. The outermost `withRetry` rolls the whole attempt back and runs it again. This holds for the pipelines' `withRetry` (§11.1, §11.2) and the saga handler's (§13.3).

---

## 12. Projection System

### 12.1 Projection\<TDb>

**Implements:** `EventHandler`.

**Properties:**

- `name: string` (abstract) — unique projection name.
- `db: TDb` — database for read model updates.
- `processedEvents: ProcessedEventStore` — idempotency tracking.

**`handle(event)` flow:**

1. `alreadyProcessed(event)` → check `processedEvents.exists(name, instanceId, event.id)`.
2. If processed → return (skip).
3. Find `on[EventName]` method via bracket notation.
4. If found → call handler (may throw).
5. If not found → skip (unknown event type — mark as processed to prevent retry).
6. `markProcessed(event)` → insert into `processed_events`.

**Sharding (`ShardProjection`):** Override `getInstanceId(event)` to return per-shard instance ID. Each shard processes only events matching `hash(shardKey) % shardCount`; an event for another shard is neither handled nor marked by this one.

**Rebuild hooks:** `onRebuildStart()` (drop tables), `onRebuildComplete()` (create indexes).

### 12.2 Convention-Based Dispatch

No decorators. Method name convention:

- `onAccountOpened(event)` — handles `AccountOpened`.
- `onMoneyDeposited(event)` — handles `MoneyDeposited`.

Dispatch via: `this["on" + event.eventName]`. If not found → silently skip + mark as processed.

### 12.3 ProcessedEventStore

```
interface ProcessedEventStore:
  exists(handlerName, handlerInstance, eventId) → boolean
  markProcessed(handlerName, handlerInstance, eventId) → void  // idempotent
  count(handlerName, handlerInstance?) → int
  deleteByHandler(handlerName, handlerInstance?) → int
  deleteOld(olderThan) → int
```

**Composite key:** `(handler_name, handler_instance, event_id)`.

- Projection: `handler_name` = projectionName, `handler_instance` = projectionName (or shard name).
- Saga: `handler_name` = sagaType, `handler_instance` = sagaId.

---

## 13. Process Manager (Saga) System

### 13.1 ProcessManager\<TState>

**Properties:**

- `sagaId: string` — = `correlationId` from starting event.
- `state: TState` — user-defined state (persists between events).
- `status: SagaStatus` — `RUNNING` | `COMPENSATING` | `COMPLETED` | `FAILED`.
- `currentStep: string | null` — the last step whose outcome the saga saved: the name of a step in `steps`, or null before the first (P9).
- `steps: string[]` — declared once per saga type: its forward steps, in order.
- `stepOf: Map<eventName, stepName>` — declared once per saga type: for each event that reports a step's outcome (its success, handled by `continueWhen` or `completedWhen`, or its failure, handled by `compensateWhen`), the step it reports on. The starting event and `SagaTimeout` report on no step.
- **Declared steps are checked** (P9): building the app (§25.1, §29.1) fails with a configuration error, code `SAGA_STEPS_UNDECLARED`, when a saga type declares no `steps`, when an event that one of its `continueWhen`, `compensateWhen` or `completedWhen` handlers takes has no step in `stepOf`, or when `stepOf` names a step that is not in `steps`. The error names the saga type and each event at fault. The starting event and `SagaTimeout` need no step. Without the check, an undeclared event would never be early, and P9 would come back unnoticed.
- `earlyEventWindow: Duration` — declared once per saga type, beside `steps` and `stepOf`; default 15 minutes. How long an early event is retried before it is dead-lettered (§13.3, P19).
- `compensationWindow: Duration` — declared once per saga type; by default the longer of 24 hours and twice its timeout (§19.3). How long the timeout scheduler keeps resuming a `COMPENSATING` saga after its last save before it gives up on it (§19.1, P20). A window no longer than the timeout fails the build with `INVALID_CONFIGURATION`, since the scheduler would give up on every compensating saga it found.
- `failureReason: string | null` — set when compensation begins, or when the saga fails without compensating (§9.2).
- `compensations: CompensationStack` — LIFO stack of step names, saved with the saga (§13.5, P7).

**`handle(event)` flow:**

1. If terminal (`COMPLETED`/`FAILED`) → throw `SagaAlreadyCompletedError`, except a `continueWhen` or `completedWhen` event for a `FAILED` saga: that is a late step, handled as in §13.2 (P14).
2. Find the handler via convention. With no saga stored, only a `startsWhen` handler is looked for. With a saga stored, the priority is `completedWhen` > `compensateWhen` > `continueWhen`, and `startsWhen` is taken only when none of those takes the event (→ `SagaAlreadyStartedError`, §13.2). An event that both starts a saga and continues one therefore starts it when none is stored, and continues it otherwise.
3. If no handler found:
   - No saga stored for this saga ID → throw `SagaNotStartedError`.
   - A stored saga (`RUNNING` or `COMPENSATING`) → return `[]` (ignored), even one whose `currentStep` is still null.
4. Validate transition via `SagaStateMachine`.
5. If invalid → throw appropriate error.
6. Execute handler → get commands. A `compensateWhen` handler gets its commands from the stack, one entry at a time (§13.5). The framework sets each command's envelope: `id` derived from the saga type, `event.id`, the command's index and `event.occurredAt` (§2.2), `correlationId = sagaId` and `causationId = event.id` (§13.4). An `id` the handler gave the command is replaced. A compensating command's `id` comes from its stack entry instead (§2.2, P8).
7. Apply transition (update status if needed).

**Deterministic handlers** (P2): for a given event and saga state, a handler returns the same commands, with the same fields, in the same order. It reads no clock, random number or outside state; a time it needs comes from the event (`occurredAt`) or the saga state. §13.3 handles an event again after a redelivery or a save conflict, and the derived IDs only make that safe when each index names the same command as before: a handler that returns something else at index `i` has its command dropped as a duplicate of the earlier one.

**Convention:**

- `startsWhen[EventName](e)` — starts a new saga.
- `continueWhen[EventName](e)` — continues (intermediate step).
- `compensateWhen[EventName](e)` — compensation (sets `COMPENSATING`).
- `completedWhen[EventName](e)` — completion (sets `COMPLETED`, terminal).

### 13.2 SagaStateMachine

**States:** `INITIAL`, `RUNNING`, `COMPENSATING`, `COMPLETED`, `FAILED`.

```
INITIAL + startsWhen → RUNNING
INITIAL + (other) → SagaNotStartedError

RUNNING + continueWhen → RUNNING (stays)
RUNNING + compensateWhen → COMPENSATING
RUNNING + completedWhen → COMPLETED
RUNNING + startsWhen → SagaAlreadyStartedError

COMPENSATING + continueWhen → COMPENSATING (stays): late step, held
COMPENSATING + compensateWhen → COMPENSATING (stays)
COMPENSATING + completedWhen → COMPENSATING (stays): late step, held
COMPENSATING + startsWhen → SagaAlreadyStartedError

COMPLETED + (any) → SagaAlreadyCompletedError
FAILED + continueWhen → FAILED (stays): late step, undone
FAILED + completedWhen → FAILED (stays): late step, undone
FAILED + (other) → SagaAlreadyCompletedError
```

A **late step** is one whose success is reported after the saga has started compensating, typically after a timeout (§19.1): its command was sent before compensation began and finished later.

- **Held** (`COMPENSATING`, P13): the handler runs, so the step's compensation is registered (`registerCompensation`, §13.5), but none of the commands it returns are dispatched: the saga never moves forward again. `completedWhen` does not complete the saga. The step is compensated with the rest of the stack: its entry is now on top, and the handler goes on to compensate as for `compensateWhen` (§13.3), popping it first. Before this rule the handler's forward commands restarted a saga being compensated, and a late `completedWhen` completed it.
- **Undone** (`FAILED`, P14): the saga has nothing left to compensate, but the late step did finish, so it must be undone. The handler runs only to learn which compensation it registers; it dispatches the commands of that entry's factory and nothing else, and the saga stays `FAILED`, unchanged. The commands' IDs are derived for a late step (§2.2): from the saga type, the saga ID, the step's name and the command's index. The event is not an error: it is marked processed and acked (§13.3). Before this rule it was rejected with `SagaAlreadyCompletedError` and acked, and the step was never undone.

### 13.3 SagaEventHandler

Wraps `ProcessManager` as `EventHandler`:

1. Idempotency: `processedEvents.exists(sagaType, sagaId, eventId)`.
2. Load saga: `sagaStore.load(sagaType, event.correlationId)`, and keep the record's `version`.
3. If not found + `startsWhen` match → create new, with version 0.
4. If not found + no `startsWhen` match → skip.
5. `saga.handle(event)` → get commands.
6. Dispatch commands BEFORE saving state (if dispatch fails, state NOT saved → retry with old state). Inside an active unit of work the order is the other way round: step 7 first, then step 6 (see **Inside a unit of work** below, P18).
7. Finish the event, in one write (P10): the versioned save `sagaStore.save(input, expectedVersion)`, with the version kept in step 2 (§9.1), and the `processed_events` mark. When the handling ends the saga, the save writes the terminal status in the same statement: `COMPLETED` with `completedAt`, or `FAILED` with `failureReason`. There is no separate `complete()` or `fail()` call.

**An ignored event** (§13.1 step 3) finishes with no write: no save and no mark. It is acked, and handling it again ignores it again.

**An event for an ended saga:** `saga.handle` throws `SagaAlreadyCompletedError` for a `COMPLETED` saga, and for a `FAILED` one when the event is not a late step (§13.2). The handler doesn't let it out. A straggler, such as a second reply to a step of a saga that has since completed, is routine, not a fault: the handler writes nothing, logs it at info level and returns, so the event is acked and never dead-lettered. A `SagaTimeout` for an ended saga returns the same way, and the scheduler has nothing to do (§19.1). `SagaAlreadyStartedError` is not swallowed: a second start for one saga ID is a fault.

**Early events** (P9): step 6 dispatches step `i + 1`'s commands before step 7 saves step `i`, so the event that reports on step `i + 1`, its success or its failure, can arrive before the saga has saved step `i`. Handled on the saga as loaded, it would miss step `i`: a failure would compensate without step `i`'s entry on the stack. So, after step 2 loads the saga, if the saga is `RUNNING`, the handler checks the event against `currentStep`. A `COMPENSATING` or `FAILED` saga moves forward no more and has no early events: whatever `currentStep` is, an event that reports a step's success is a late step (§13.2), and one that reports a failure goes to `compensateWhen`. For a `RUNNING` saga:

- let `n` be the position of `stepOf(event)` in `steps`, and `c` the position of `currentStep` (−1 when it is null);
- if `n > c + 1`, the event is **early**: the handler throws `SagaEventEarlyError` (code `SAGA_EVENT_EARLY`, category `concurrency`, retryable) with `sagaType`, `sagaId`, `eventStep` and `currentStep` in its context. It writes nothing and does not mark the event;
- the queue consumer leaves the message unacked and retries it with a delay (§10.5), and catch-up stops at it and tries again next run (§18.3), by when step `i` is saved;
- **but not forever** (P19): an early event is retried only while `now − event.occurredAt` is under the saga type's `earlyEventWindow`. After that the handler dead-letters it (§21.1) with code `SAGA_EVENT_EARLY`, writes nothing else, and returns, so the queue acks it and catch-up moves past it. The event stays unmarked, so a replay of the dead letter (§21.2) handles it once the step before it is saved. Without a window, an event whose step before it never gets saved, because that step's event was lost or dead-lettered itself, would be retried for good and, in catch-up, hold up its subscription;
- **a saga left waiting** on a dead-lettered event is ended by its timeout (§19.1). A replay after that finds the saga `COMPENSATING` or `FAILED`, and the event is a late step (§13.2, P13, P14): held and compensated, or undone;
- an event with no step, and one whose step is at or before `c + 1`, is handled as usual.

Inside a unit of work an event is no longer early because of the nesting: the handler saves before it dispatches, and loads see the unit's own writes (P18). An event that is still early there fails the command: `withRetry` retries only `OptimisticConcurrencyError` (§11.5), so the outermost one does not retry it, and a rerun would nest the same way.

**Inside a unit of work** (P18): when the handler has joined an active unit of work (a strong command's, §11.1), it finishes the event first, the save and the mark of step 7, and only then dispatches (step 6). A command it dispatches runs nested in the same call (§11.1), and that command's event can reach this saga before the handler returns. Dispatching first, that event would load the saga before the save that shows it the step: a new saga would not exist yet, and step 4 would skip the event; an existing one would be a step behind, and the event after it would be early. Either way the saga never completes. Saving first is safe here: a dispatch that fails rolls the save back with the rest of the unit, so the reason step 6 comes first outside a unit of work, not saving a state whose commands were never sent, does not apply. Compensation does the same per entry: it saves the pop, then dispatches the entry's commands. Outside a unit of work (the queue consumer, catch-up) the order stays step 6, then step 7.

**One write** (P10): the save that finishes an event and its mark are one write: a transaction, or one D1 batch, in the unit of work of §11.4. The handler joins the active unit of work (a strong command's, §11.1), or begins and commits its own (the queue consumer and catch-up). Inside it the mark is a plain insert, not the idempotent `markProcessed`. As two writes, a crash between them, or a second delivery between them, left a saved saga with no mark, and the event was applied again. In one write:

- a crash leaves both or neither, and a redelivery finds the mark or a saga as it was;
- when another run has already marked the event, the mark's key rejects the write, nothing is saved, and the run acks the event as a repeat, without handling it again;
- inside a strong command's unit of work the event was raised in that same unit, so no other run can have marked it. A rejected mark there is thrown as `OptimisticConcurrencyError`: the outermost `withRetry` rolls the unit back and runs the attempt again (P16);
- **at SQL level:** `UPDATE sagas ... WHERE ... AND version = ?` (or the `INSERT` of a new saga) and `INSERT INTO processed_events (handler_name, handler_instance, event_id) VALUES (?, ?, ?)` in one batch or transaction. 0 rows on the update is a conflict (§9.1); a key violation on the insert is a repeat.

**A `SagaTimeout`** (§19.1, P12) is not stored and never redelivered, so it has no mark. For a `RUNNING` saga the handler runs `compensateWhenSagaTimeout` and, before step 6, claims the saga: it saves it `COMPENSATING` with `expectedVersion = sagaVersion` and dispatches nothing. A conflict there is not retried: the saga moved on, and the error goes to the scheduler, which logs it. After the claim, compensation runs as below, from the claim's version. For a saga already `COMPENSATING` there is no claim, and `compensateWhenSagaTimeout` is not called, so a saga type without one is resumed too: compensation runs as below, from `sagaVersion`, and the first save is the first entry's. A conflict on any of these saves is not retried either (P20).

**Compensating** (P7): when step 5 runs a `compensateWhen` handler, steps 6 and 7 repeat once per stack entry. Pop the top entry, call its factory and dispatch its commands, then save the saga with that entry gone (versioned, with the version of the last save). Then the next entry. Inside a unit of work each save comes before its entry's dispatch (P18). Only the last save, which leaves the stack empty and the saga `FAILED`, finishes the event, so only it carries the mark; the saves before it are versioned saves alone. A crash between two saves leaves the stack as last saved: the redelivered event pops the same entry again, and its commands have the IDs they had (§2.2, P8), so they are duplicates. A saga with an empty stack when compensation starts goes straight to `FAILED`.

**On a conflict** (P1): the save in step 7 throws `OptimisticConcurrencyError` when another run saved the saga after step 2. The handler then reloads the saga and handles the event again: it runs steps 2–7 inside `ConcurrencyChecker.withRetry` (§16.2), so each attempt starts from the saga as now stored, with that run's change included. The new attempt dispatches its commands again in step 6. A command a saga creates has an ID derived from the saga and the event (§2.2), so a resent command has the ID of the one sent before and the command pipeline drops it as a duplicate (§14.1). When the retries run out the error goes up, the event is not acked, and the queue delivers it again. Inside an active unit of work (a saga run by a strong command's `publishAll`) the handler does not reload in place: the conflict goes up to the outermost `withRetry`, which runs the whole attempt again (§11.5, P16).

### 13.4 Saga Correlation

`sagaId = event.correlationId`. All events in the causation chain share this ID.

**Correlation propagation:**

- Saga dispatches command with `correlationId = sagaId`, `causationId = event.id`.
- Command handler sets `ExecutionContext` with these values.
- Aggregate's `raise()` enriches events with these values.
- Events flow back to saga via `SagaEventHandler` → loads by `event.correlationId`.

### 13.5 CompensationStack

LIFO stack of step names, saved with the saga (P7):

```
compensation(stepName, factory: (state) => Command[]) → void  // declared once per saga type
registerCompensation(stepName) → void   // in a handler: push the step's name
popCompensation() → Command[]           // pop ONE entry, call its factory
```

- **Stored as names.** The stack is a list of step names, oldest first, saved with the saga (`SagaRecord.compensations`, §9.2). A function can't be stored; a name can, and a saga loaded from the store has the stack it was saved with.
- **Each name maps to its factory.** A saga type declares one factory per step name. `registerCompensation` with a name that has no factory is `INVALID_CONFIGURATION`. The factory is called at compensation time, with the saga's state as loaded then, not at registration.
- **One entry at a time.** `compensateWhen` pops one entry, dispatches its commands, and the handler saves the saga, then the next; once the stack is empty the saga is `FAILED`, in the same versioned save (§13.3). Popping the whole stack before saving (the old `getCompensationCommands`) is gone.
- **IDs from the entry.** A compensating command's ID is derived from the saga type, the saga ID, the entry's position, its step name and the command's index (§2.2, P8).

---

## 14. Idempotency

### 14.1 Command Idempotency

**Table:** `processed_commands` (PK: `command_id`).

```
interface CommandIdempotencyStore:
  exists(commandId) → boolean
  markProcessed(commandId, commandType, handlerName, result) → void  // idempotent
  getResult(commandId) → CommandResult | null   // the first run's result; null for an ID not marked, or a mark from before revision 2
  getProcessedAt(commandId) → Date | null
  count(handlerName?) → int
  list(handlerName, options?) → ProcessedCommand[]  // oldest first (processed_at, then command_id); options as §8.1
  deleteOld(olderThan) → int
```

```
CommandResult: { commandId, events: EventRef[] }   // EventRef: { eventId, eventType, streamId, version } (§4.2)
```

**The mark keeps the first result** (P5). The `processed_commands` row stores, in its `result` column (JSON), the command ID and each appended event's ID, type, stream ID and version, in append order. It is written once, with the mark, and never changed. A repeat of the command is answered from it, so a client that retries after losing the first answer gets the same answer it missed: the IDs and versions of the events its command produced, not an error. The result holds no event data; a caller who needs the events loads them by ID.

**A repeat** is found in one of two places, and both give `CommandDispatchResult { status: 'duplicate', events: result.events }` (§4.2):

- the check before dispatch finds the mark: the pipeline reads `getResult(commandId)`;
- in either mode, the key rejects the mark because another run marked the command first (§11.1, §11.2): the whole unit of work rolls back, with nothing it wrote kept (events, projections, sagas, nested commands), and the pipeline reads that run's result the same way. It is not retried.

A mark written before revision 2 has no result (§27.1): its repeat is answered `duplicate` with `events: []`.

`COMMAND_ALREADY_PROCESSED` may signal a repeat inside the pipeline, for example from an adapter whose insert hit the key, but the pipeline always turns it into the `duplicate` result. It never reaches a caller or an HTTP answer, and it is not retryable: a retry would find the same mark (§22.2).

**TTL:** 7-day retention, kept by the cleanup job (§21.1). After it a repeated command ID is not recognised and runs again.

**Pipeline integration:** Check before dispatch, and re-check on each retry. In both modes the mark is written inside the unit of work, so a nested command's mark commits or rolls back with the outer command's writes (§11.1, P17). In eventual mode the mark is written in the same atomic write as the command's events (a transaction, or one D1 batch), and the bus publishes the events only after that write commits (§11.2, P3). In both modes the mark is a plain insert, not the idempotent `markProcessed`: when another run has already marked the command, the key rejects the insert, the whole write fails with nothing kept, and the run treats the command as a repeat. Two strong runs of one command usually meet first at the stream's version (§7.3); the retry then finds the mark in step 2.1. The key catches the rest, such as a command whose handler appends to a different stream each run.

- **At SQL level:** `INSERT INTO processed_commands (command_id, ...) VALUES (?, ...)` is one statement of the batch or transaction that appends the events; a primary-key violation on it is the repeat.

### 14.2 Projection/Saga Idempotency

**Table:** `processed_events` (PK: `(handler_name, handler_instance, event_id)`).

Already covered in sections 12.3 and 13.3. For a saga, the mark and the save that finishes the event are one write, and the mark's key turns a second run of the same event into a repeat, acked without being handled (§13.3, P10).

**TTL:** 30-day retention, kept by the cleanup job (§21.1).

### 14.3 Idempotent Read Model Updates

Read model SQL should be idempotent:

- `INSERT ... ON CONFLICT DO UPDATE` (upsert).
- `INSERT ... ON CONFLICT DO NOTHING` (insert if not exists).
- For incremental updates (`balance += amount`): use event-sourced read model pattern (record each change as a separate row keyed by `event_id`).

---

## 15. Consistency Modes

### 15.1 Strong Consistency

- `InMemoryEventBus` — synchronous dispatch to projections/sagas.
- `UnitOfWork` — all writes (events + projections + sagas) in one DB transaction.
- Fail-fast: if any handler fails, transaction rolls back.
- Higher latency (waits for all handlers).
- **Best for:** create commands, critical mutations, read-after-write guarantees.

### 15.2 Eventual Consistency

- `CloudflareQueueEventBus` / `SqsWakeUpBus` — enqueue events, or a wake-up, after the commit.
- `UnitOfWork` — the event append and the `processed_commands` mark in one write (§11.2, P3).
- Lower latency (returns immediately after enqueue).
- Projections/sagas update asynchronously via queue consumer.
- Cron dispatcher is the safety net (reads from event store, catches up).
- **Best for:** high-frequency updates, integration events, analytics.

### 15.3 Per-Command Override

```
.consistency('eventual')  // framework default
.command(OpenAccount, Handler, { consistency: 'strong' })  // override
```

Builder creates two repos per aggregate + two event buses + two pipelines. `Framework.dispatch()` routes based on per-command override.

### 15.4 Hybrid Event-Sourced + State-Only

Per aggregate:

- `repository('event_sourced')` — events stored in event store, state replayed.
- `repository('state')` — state stored in dedicated table, events still published for projections/sagas.

Both modes raise domain events via `raise()`. Both publish via `EventBus`. The difference is persistence: event store vs dedicated table.

---

## 16. Concurrency Control

### 16.1 Optimistic Concurrency

Every `appendToStream` receives `expectedVersion`. The adapter checks:

- `stream_version == expectedVersion` → proceed.
- Mismatch → throw `OptimisticConcurrencyError`.

### 16.2 Retry

`ConcurrencyChecker.withRetry(operation)`:

- Retries on `OptimisticConcurrencyError` (not on domain/config errors).
- Exponential backoff: `initialMs * multiplier^attempt`, capped at `maxMs`.
- Jitter: ±10% random offset.
- Defaults as §11.5: 3 retries, 10ms → 20ms → 40ms, `maxMs` 1000.

On retry: reload aggregate (gets latest version) → re-execute command → re-save.

---

## 17. Compensation Tracking

### 17.1 CompensationStack

LIFO stack on `ProcessManager`:

```ts
// Declared once per saga type: each step name maps to its factory.
static compensations = {
  refundWithdrawal: (state) => [new RefundMoney(state.from, state.amount)],
  reverseDeposit:   (state) => [new ReverseDeposit(state.to, state.amount)],
};

// In each continueWhen handler, once the step is done:
this.registerCompensation('refundWithdrawal');

// In the compensateWhen handler:
compensateWhenTransferFailed(e) {
  return this.popCompensation();
  // First save: [ReverseDeposit] (step 2). Next save: [RefundMoney] (step 1). Then FAILED.
}
```

Persisted with the saga as `["refundWithdrawal", "reverseDeposit"]` (§9.2, P7). The handler pops one entry per save (§13.3).

---

## 18. Subscription & Catch-Up

### 18.1 Subscription Cursor

**Table:** `subscriptions` (PK: `subscription_name`).

```
Subscription: { name, streamId?, lastSeen?, lastPosition, createdAt, failedEventId?, failedAttempts }
```

- `streamId = null` → `$all` (global stream).
- `streamId = "BankAccount-acc-001"` → per-aggregate stream.
- `streamId = "BankAccount"` → category stream.
- `lastSeen` = the last processed event's ID, and `lastPosition` (`subscriptions.last_position`) its position; `ackSubscription` writes both, reading the position from the event as it acks. Catch-up reads the events with a position above `lastPosition`, in position order (`loadAllAfterPosition`, `loadStreamAfterPosition`, §3.2, P4). A new cursor has `lastSeen` null and `lastPosition` 0, and reads from the first position.
- **By position, not through the event:** the cursor doesn't need its last event to still exist, so deleting a stream (`deleteStream`) never strands a subscription. A cursor with `lastSeen` set and `lastPosition` 0, written by an adapter that didn't keep positions, resolves `lastSeen` to its event's position once and stores it; when that event is gone, the read throws `EVENT_LOAD_FAILED` naming the subscription, rather than returning nothing.
- **Not by ID:** reading `event_id > lastSeen` strands an event whose ID is lower than `lastSeen` but whose append committed after the cursor moved past `lastSeen`. No later read returns it.
- **At SQL level:** `SELECT ... FROM events WHERE position > ? ORDER BY position LIMIT ?`, with the cursor's `last_position` (and `AND stream_id = ?`, or `AND stream_category = ?`, for a stream subscription).

### 18.2 SubscriptionManager

```
class SubscriptionManager:
  register(name, options?) → void          // in-memory tracking
  ensureAllSubscriptions() → string[]      // create the missing ones in the DB (lastSeen null); returns the names it created, [] when none
  get(name) → Subscription | null
  list() → Subscription[]
  advance(name, lastSeenEventId) → void   // as ackSubscription: writes lastSeen and lastPosition; idempotent (only forward, by position)
  delete(name) → void
  isCaughtUp(name) → boolean               // the read catch-up would make next, with maxCount 1, returns no event
  areAllCaughtUp() → boolean
  getLagReport() → LagReport               // per-subscription status
  reset(name) → void                       // delete + recreate (for rebuild)
  resetAll() → void
```

```
LagReport: { subscriptions: SubscriptionLag[], allCaughtUp }   // in name order
SubscriptionLag: { name, streamId, lastSeen, lastPosition, caughtUp, failedEventId, failedAttempts }
```

`isCaughtUp` reads what the subscription reads: the global stream for a `$all` cursor, its own stream or category for a stream subscription. `register`, `get`, `list` and `delete` keep and read cursors as `subscribe`, `getSubscription`, `listSubscriptions` and `deleteSubscription` do (§3.2); `list` is in name order.

### 18.3 CronDispatcher

Pull-based catch-up:

1. `listSubscriptions()` — get all subscription cursors.
2. For each: `loadAllAfterPosition(lastPosition, batchSize)` or `loadStreamAfterPosition(streamId, lastPosition, batchSize)` (§18.1). `batchSize` defaults to 100.
3. For each event: `handler.handle(event)` → `ackSubscription(name, event.id)`.
4. On an error the `DeadLetterWriter` decides (§21.2), counting the runs that failed on this event in the cursor's `failedEventId` and `failedAttempts` (the first failure on an event sets them to it and 1, each later one adds 1). `retry` → stop this subscription, and the next run tries the event again. `dead-lettered` → advance the cursor past the event, clearing both, and go on. A successful event clears them too. An early saga event past its window is dead-lettered by the handler, which returns, so the cursor moves past it instead of stopping there: one saga can't hold up the subscription (§13.3, P19).
5. `hasMore` flag for pagination: true when the batch read was full (`batchSize` events), whether or not more remain, so a pass that ends exactly at the last event reports `true` and the next finds nothing.

### 18.4 BackpressureController

Wraps `CronDispatcher` with:

- Time budget (`maxDurationMs` — default 25s for CF Workers).
- Event budget (`maxEventsPerRun` — default 10K).
- Per-subscription pass limit (`maxPassesPerSubscription` — default 10).
- Throttle delay between batches (default 0).
- Progress reporting, as the run's result:

```
BackpressureReport: { eventsProcessed, durationMs, eventsPerSecond, stoppedBy, subscriptions: { name, eventsProcessed, passes, hasMore }[] }
```

`eventsPerSecond` is `eventsProcessed / (durationMs / 1000)`, and 0 when `durationMs` is 0. `stoppedBy` is `caught-up` when every subscription's last pass had `hasMore` false, `time` or `events` when that budget ended the run, and `passes` when the run ended with a subscription still at `hasMore` after `maxPassesPerSubscription` passes. When more than one holds at the end of the same pass, the first of `time`, `events`, `passes` is reported.

---

## 19. Timeout Scheduling

### 19.1 SagaTimeoutScheduler

Runs periodically (Cron Trigger, or the `worker` role under the `saga-timeouts` lease, §24.4.2):

1. `sagaStore.loadTimedOut(threshold, { sagaType, maxCount })` — find the scheduler's saga type's sagas with status IN (`RUNNING`, `COMPENSATING`) and `updated_at < threshold`, oldest `updated_at` first, at most `maxCount`. Keep each record's `version`.
2. For each timed-out saga:
   1. A `COMPENSATING` saga whose `now − updatedAt` has reached its saga type's `compensationWindow` (§13.1) is given up on, below, without calling the handler (P20).
   2. Any other `COMPENSATING` saga is resumed, whether or not its saga type has `compensateWhenSagaTimeout`: create a `SagaTimeout` event, with `sagaVersion` = the version the query read → dispatch via `SagaEventHandler.handle()`, which goes on popping the stack from that version (§13.3). It saves no claim and doesn't call `compensateWhenSagaTimeout` again, so the saga is saved only when an entry is popped, and `updatedAt` moves only with progress. A compensation that keeps failing, retryably or not, runs out of window; a saga that keeps making progress never does (P20).
   3. For a `RUNNING` saga, check if saga has `compensateWhenSagaTimeout` handler (via routing table).
   4. If yes → create `SagaTimeout` event, with `sagaVersion` = the version the query read → dispatch via `SagaEventHandler.handle()` (§13.3), which claims the saga (below) and compensates it.
   5. If no → `sagaStore.fail(sagaType, sagaId, 'timeout', version)`, a versioned write with the version the query read (§9.1). A conflict means the saga completed or moved on after the query, and the scheduler drops it (P11). A saga type without the handler doesn't compensate on timeout: the entries on the stack stay in `compensations`, unrun, and no dead letter is written.
3. If handling the `SagaTimeout` throws a retryable error (§22.1), the scheduler logs it and leaves the saga as it is; the next run finds it again if it is still timed out, and resumes it (P11). If it throws a non-retryable one, another run can't succeed, so the scheduler gives up on the saga at once (P20). The query and the handling are not one write, so the saga may have ended or moved on in between: the handler then finds it ended and returns without writing (§13.3), or throws a conflict, which is retryable. Giving up reloads the saga first, so one that has ended is left as it is.

**Giving up** (P20): the scheduler reloads the saga. If it is still `RUNNING` or `COMPENSATING`, it calls `sagaStore.fail(sagaType, sagaId, 'compensation-stuck', version)`, a versioned write with the version it reloaded, and writes a dead letter (§21.1) in the same unit of work (§11.4): `handlerName` the saga type's handler, `eventType` `SagaTimeout`, `eventId` the ID of the `SagaTimeout` it dispatched (a new one when it gave up without dispatching one), `errorCode` `SAGA_COMPENSATION_STUCK`, the error that stopped it, and a payload with `sagaType`, `sagaId` and the step names still on the stack. `fail` leaves `compensations` as it is, so a `FAILED` saga whose stack isn't empty is one whose compensations didn't all run. A conflict, or a saga that has ended, leaves it as it is: it moved on, and a run finds it again if it is still timed out. An operator who has fixed the cause replays the dead letter (§21.2).

**The claim** (P12): for a `RUNNING` saga, `compensateWhenSagaTimeout` first saves the saga `COMPENSATING`, a versioned write with `expectedVersion = sagaVersion` that dispatches nothing, and only then pops the stack (§13.3). Dispatching the first compensation before that save would let a late event complete the saga in between, and the compensation would already be sent. After the claim, a late event conflicts with it, reloads, and finds the saga `COMPENSATING` (§13.2). A conflict on the claim itself means the saga moved on after the query: the scheduler drops it, without a retry. A saga already `COMPENSATING` gets no claim: a late event finds it `COMPENSATING` already and is held (§13.2, P13), and a claim would only move `updatedAt`, so its window would never run out (P20).

**The lease** saves work: one run at a time does the query. It doesn't make the saga correct. A run can stall past its lease, and the next run overlaps it; both may query, load and handle the same saga. That is safe: the claim and every save are versioned, so the run that writes second conflicts, and drops the saga or reloads it and finds it compensating or ended.

### 19.2 SagaTimeout Event

Synthetic event — NOT stored in event store. Created by scheduler, dispatched directly to `SagaEventHandler`.

```
SagaTimeout: extends DomainEvent
  - sagaType: string
  - sagaId: string
  - lastStep: string | null   // the saga's currentStep as the query read it
  - sagaVersion: int   // the version the scheduler's query read; the claim's expectedVersion (§19.1)
  - correlationId = sagaId
```

**Handler convention:** `compensateWhenSagaTimeout(e: SagaTimeout)`.

### 19.3 Configurable Timeout

Per saga type — separate `SagaTimeoutScheduler` instances with different `timeoutMs`. Each scheduler handles its own saga type only: it passes `sagaType` to `loadTimedOut`, so a short timeout never times out another type's sagas. Each saga type's `compensationWindow` (§13.1) defaults to the longer of 24 hours and twice its timeout (P20).

---

## 20. Rebuild System

### 20.1 ProjectionRebuilder

```
rebuild(projection, options?) → RebuildResult
rebuildAll(projections[], options?) → RebuildAllResult
rebuildShards(shardManager, options?) → RebuildAllResult
```

**Flow:**

1. `projection.onRebuildStart()` — user drops/truncates read model tables.
2. `subscriptionManager.reset(name)` — delete + recreate subscription (`lastSeen = null`).
3. `processedEvents.deleteByHandler(name)` — clear idempotency records.
4. Replay: `cronDispatcher.catchUp(name)` repeatedly until `hasMore = false`.
5. `projection.onRebuildComplete()` — user creates indexes, updates stats.

**Options:** `continueOnError`, `resetIdempotency`, `callHooks`, `batchSize`, `maxPasses`.

- `callHooks` (default true): call steps 1 and 5. `resetIdempotency` (default true): run step 3. `batchSize` (default the CronDispatcher's) and `maxPasses` (default unlimited) bound step 4.
- `continueOnError` (default false): an event the projection fails on during a rebuild is not retried across runs as catch-up does (§18.3). With false, the rebuild stops there, leaves the cursor before the event, skips step 5, and its `RebuildResult` names the event and the error. With true, the event is dead-lettered at once, whatever the error, and the rebuild goes on.
- `maxPasses` reached before `hasMore` is false stops the rebuild there, without step 5.
- `rebuildAll(projections, options)` rebuilds each projection in the order given, one at a time, with the same options. `RebuildAllResult`: `{ results: RebuildResult[], completed }`, `completed` true when every result is. With `continueOnError` false it stops after the first result that is not completed, and the projections after it have no result. `rebuildShards(shardManager, options)` is `rebuildAll` over the shard manager's projections, in shard order. A shard manager holds one `ShardProjection` per shard of a sharded projection (§12.1), shards numbered 0 to `shardCount − 1`; shard order is that number.
- `RebuildResult`: `{ projection, eventsProcessed, passes, completed, failedEventId?, error? }`. `completed` is true when step 4 ran until `hasMore` was false, whether or not `callHooks` let step 5 run. `eventsProcessed` counts the events the projection handled; a dead-lettered one is not counted.

### 20.2 SagaRebuilder

```
rebuildInstance(sagaCtor, sagaId, options?) → SagaRebuildResult
rebuildType(sagaCtor, options?) → SagaRebuildAllResult
rebuildAll(sagaCtors[], options?) → SagaRebuildAllResult[]
```

**Flow:**

1. `sagaStore.delete(sagaType, sagaId)` — remove corrupted state.
2. `processedEvents.deleteByHandler(sagaType, sagaId)` — clear idempotency.
3. `eventStore.loadByCorrelationId(sagaId)` — all events in chain.
4. Create `SagaEventHandler` with `NullCommandDispatcher` (commands discarded).
5. Replay each event through the handler.
6. Saga state reconstructed. Commands NOT dispatched (already executed).

```
SagaRebuildResult: { sagaType, sagaId, eventsReplayed, status }   // status after the replay; null when the events start no saga, which then stays deleted
SagaRebuildAllResult: { sagaType, results: SagaRebuildResult[] }
```

- `rebuildType(sagaCtor)` first collects the IDs of every stored saga of the type (`loadByStatus` for each status, with `sagaType`, page by page), then rebuilds each with `rebuildInstance`, one at a time, in the order collected.
- `rebuildAll(sagaCtors)` is `rebuildType` for each, in the order given.
- Step 2 clears the instance's marks only: `deleteByHandler(sagaType, sagaId)` leaves every other saga's.

---

## 21. Dead Letter Queue

### 21.1 DeadLetterStore

```
interface DeadLetterStore:
  write(entry: DeadLetterInput) → void
  list(handlerName, options?) → DeadLetterEntry[]  // oldest first (created_at, then id); options as §8.1
  get(eventId, handlerName) → DeadLetterEntry | null
  getById(id) → DeadLetterEntry | null
  delete(id) → void
  count(handlerName?) → int
  deleteOld(olderThan) → int
```

**TTL:** 30-day retention. The **cleanup job** keeps every retention: at least once a day it calls `processedCommands.deleteOld(now − 7 days)`, `processedEvents.deleteOld(now − 30 days)` and `deadLetters.deleteOld(now − 30 days)`. The builder can change the three periods: `.retention({ commands: Duration, events: Duration, deadLetters: Duration })`, each optional. On Cloudflare it runs in the `scheduled` handler (§26.1), on containers in the `worker` under the `cleanup` lease (§24.4.2). Running it twice at once is harmless.

### 21.2 DeadLetterWriter

A failed delivery is retried by whatever delivers it: the queue for the queue consumer (§10.5) and the wake-up worker (§24.4.3), the next run for the CronDispatcher (§18.3). Nothing retries a handler in process as well, so one failure is never retried by two loops at once. The `DeadLetterWriter` decides when that stops:

```
onFailure(handlerName, event, error, deliveries) → 'retry' | 'dead-lettered'
```

`deliveries` is how many times the event has now failed for this handler, this one included: `message.attempts` on Cloudflare Queues, `ApproximateReceiveCount` on SQS, the cursor's `failedAttempts` in catch-up.

1. A non-retryable error (§22.1) → write the dead letter, `dead-lettered`.
2. `SAGA_EVENT_EARLY` → `retry`, whatever `deliveries` is: the saga handler dead-letters the event itself once its `earlyEventWindow` has passed (§13.3, P19).
3. Any other retryable error, with `deliveries` below `maxDeliveries` (default 5) → `retry`.
4. Otherwise → write the dead letter, `dead-lettered`.

The dead letter holds `handlerName`, the event's ID and type, the event as `payload`, the error's code and message, and `attempts` = `deliveries`. The caller then acks or deletes the message, or advances the cursor. The queue's own retry limit must be above `maxDeliveries` (and last the early-event window, §10.5), so the platform never drops a message the framework has not dead-lettered.

**Replay:** `replay(id)` loads the entry, loads its event from the event store by ID (`loadByIds`, §3.2), and hands it to the handler named in the entry, as the queue consumer would. On success the entry is deleted; on failure it stays, with the new error. A handler's idempotency applies as usual, so replaying an event the handler has since marked is a repeat (§14.2): the handler does nothing, and the entry is deleted, as on success. An early saga event dead-lettered after its window (P19) is handled this way once the step before it is saved.

An entry with code `SAGA_COMPENSATION_STUCK` (§19.1, P20) has no stored event. `replay(id)` loads its saga and has the saga handler run the compensations still on its stack, newest first, removing each from `compensations` with a versioned save as it succeeds, as compensation does (§13.5). The saga stays `FAILED`. On success the entry is deleted; on failure it stays, with the new error, and the steps that did run are off the stack.

### 21.3 RetryPolicy

```
class RetryPolicy:
  shouldRetry(error, attempt) → boolean  // uses shouldRetry() from error hierarchy
  computeDelay(attempt) → int             // as §11.5: min(initialMs * multiplier^attempt, maxMs), then ±10% jitter
  withRetry(operation, onAttempt?) → T
```

Defaults: `maxRetries` 3, `initialMs` 100, `multiplier` 2, `maxMs` 5000: 100ms → 200ms → 400ms, ±10% jitter. For retrying a single call in process, such as a store call over a flaky connection. Event delivery is not retried this way (§21.2).

---

## 22. Error Hierarchy

### 22.1 Categories

| Category | Retryable | HTTP Status | Description |
|---|---|---|---|
| `domain` | No | 400 | Business rule violation — retrying won't help |
| `concurrency` | Yes | 409 | Transient conflict — retry might succeed |
| `infrastructure` | Yes | 500 | Transient failure — retry might succeed |
| `configuration` | No | 500 | Framework misconfiguration — retrying won't help |

`shouldRetry(error)` returns `error.retryable` for a `FrameworkError`. Any other error, such as a network or driver failure, counts as `infrastructure` and is retried, rather than dead-lettered or skipped.

### 22.2 Error Codes

**Domain (21 codes):**
`COMMAND_ALREADY_PROCESSED`, `INVALID_EVENT_ID`, `INVALID_CORRELATION_ID`, `INVALID_CAUSATION_ID`, `AGGREGATE_ALREADY_EXISTS`, `AGGREGATE_NOT_FOUND`, `INVALID_AGGREGATE_STATE`, `COMMAND_VALIDATION`, `INVALID_COMMAND_ID`, `INVALID_COMMAND_CORRELATION_ID`, `INVALID_COMMAND_CAUSATION_ID`, `SAGA_ALREADY_COMPLETED`, `SAGA_ALREADY_STARTED`, `SAGA_NOT_STARTED`, `COMPENSATION_FAILED`, `SAGA_COMPENSATION_STUCK`, `SAGA_TIMEOUT`, `INVALID_SAGA_TRANSITION`, `VALUE_OBJECT_INVALID`, `INCOMPARABLE_VALUE`, `VALUE_OBJECT_CONSTRUCTION_FAILED`.

**Concurrency (3 codes):**
`OPTIMISTIC_CONCURRENCY`, `CONCURRENT_MODIFICATION`, `SAGA_EVENT_EARLY`.

`COMMAND_ALREADY_PROCESSED` is a domain code, so it is not retryable. It is never an HTTP answer: the pipeline turns it into a `duplicate` result (§14.1, P5).

**Infrastructure (19 codes):**
`INTERNAL_ERROR`, `EVENT_STORE_ERROR`, `EVENT_APPEND_FAILED`, `EVENT_LOAD_FAILED`, `STREAM_NOT_FOUND`, `SNAPSHOT_STORE_ERROR`, `SNAPSHOT_LOAD_FAILED`, `SNAPSHOT_SAVE_FAILED`, `EVENT_BUS_ERROR`, `EVENT_PUBLISH_FAILED`, `EVENT_HANDLER_FAILED`, `SAGA_STORE_ERROR`, `PROJECTION_ERROR`, `PROJECTION_HANDLER_FAILED`, `PROJECTION_IDEMPOTENCY_VIOLATION`, `QUEUE_ERROR`, `SERIALIZATION_ERROR`, `OPERATION_TIMEOUT`, `DEAD_LETTER`.

**Configuration (13 codes):**
`SAGA_STEPS_UNDECLARED`, `SCHEMA_MISMATCH`, `MISSING_EVENT_HANDLER`, `UNKNOWN_EVENT_TYPE`, `DUPLICATE_EVENT_REGISTRATION`, `EVENT_VERSION_MISMATCH`, `COMMAND_HANDLER_NOT_REGISTERED`, `INVALID_CONFIGURATION`, `MISSING_DEPENDENCY`, `AGGREGATE_NOT_REGISTERED`, `PROJECTION_NOT_REGISTERED`, `SAGA_NOT_REGISTERED`, `CIRCULAR_DEPENDENCY`.

### 22.3 FrameworkError Base

```
abstract class FrameworkError extends Error:
  abstract code: string
  abstract category: ErrorCategory
  get retryable: boolean  // computed from category
  get httpStatus: int     // computed from category
  context: Map<string, any>
  cause: Error?
  toJSON() → object
  toHttpResponse() → { status, body }
  toLogEntry() → object
```

- `toHttpResponse()`: `body.error` holds `code`, `category`, `message` and `retryable`. It adds `context` for client errors (4xx) only, so server-side details never reach the caller. The `cause` is never included.
- An error that is not a `FrameworkError` reaches an HTTP caller as `500` with code `INTERNAL_ERROR`, category `infrastructure`, `retryable` true and the message `Internal error`, and nothing of the original error.
- `toLogEntry()`: logs domain errors as warnings (they are rejections, not faults), everything else as errors.
- User code may extend the category bases with its own codes, for example `class InsufficientFundsError extends DomainError`.

---

## 23. Dependency Injection

### 23.1 Token\<T>

Type-safe dependency key. Generic parameter `T` makes `resolve(token)` return `T`.

### 23.2 Container

```
class Container:
  bind<T>(token, factory, lifetime) → this        // lifetime: singleton | transient | request
  bindSingleton<T>(token, factory) → this
  bindTransient<T>(token, factory) → this
  bindScoped<T>(token, factory) → this
  bindInstance<T>(token, instance) → this           // pre-instantiated singleton
  resolve<T>(token) → T                             // throws MissingDependencyError
  resolveOrNull<T>(token) → T | null                // returns null if not registered
  has<T>(token) → boolean
  createScope() → Container                         // child container for request-scoped deps
```

**Lifetimes:**

- `singleton`: one instance per root container. Cached in root.
- `transient`: new instance every `resolve()`. No caching.
- `request`: one instance per scope (child container). Different scopes get different instances. Resolving a `request` binding from the root container throws `INVALID_CONFIGURATION`: the root has no scope to keep it in, and keeping it in the root would share it between requests. A scope resolves `singleton` bindings from the root, so every scope gets the same instance.

**Circular dependency detection:** `resolutionStack` tracks tokens being resolved. Throws `CircularDependencyError` on cycle.

---

## 24. Provider Abstraction

### 24.1 Provider Interface

```
interface Provider:
  readonly type: 'cloudflare' | 'postgres' | 'local'

  createEventStoreAdapter() → EventStoreAdapter
  createSnapshotStoreAdapter() → SnapshotStoreAdapter
  createSagaStoreAdapter() → SagaStoreAdapter
  createProcessedEventStore() → ProcessedEventStore
  createCommandIdempotencyStore() → CommandIdempotencyStore
  createDeadLetterStore() → DeadLetterStore
  createEventBus(config: { consistency, transport }) → EventBus
  createUnitOfWork() → UnitOfWork | null  // used in both modes (§11.4). Only the unmaintained DynamoDB provider returns null (Appendix A)
  initialize?() → void  // applies its adapter's migrations the database lacks (§27.4)
```

### 24.2 Implementations

| Provider | Event Store | Snapshot | Saga | Event Bus (eventual) | UnitOfWork | Init |
|---|---|---|---|---|---|---|
| LocalProvider | InMemory | InMemory | InMemory | InMemoryEventBus | InMemoryUnitOfWork | No-op |
| CloudflareProvider (D1) | D1EventStoreAdapter | D1SnapshotStoreAdapter | D1SagaStoreAdapter | CloudflareQueueEventBus | D1UnitOfWork | Its adapter's migrations, at-insert (§27.3) |
| PostgresProvider | PostgresEventStoreAdapter | PostgresSnapshotStoreAdapter | PostgresSagaStoreAdapter | SqsWakeUpBus (§24.4.3) | PostgresUnitOfWork | Its adapter's migrations, sequenced (§27.3) |

The maintained providers are these three. DynamoDB and Lambda are in Appendix A, not maintained.

### 24.3 D1EventStoreAdapter (SQLite)

- `appendToStream`: `db.batch([UPDATE streams SET version = ? WHERE stream_id = ? AND version = expected (INSERT for a new stream), INSERT events ...])`.
- `loadStream`: `SELECT ... FROM events WHERE stream_id = ? AND stream_version > ? ORDER BY stream_version`.
- `loadAll`: `SELECT ... WHERE position > ? ORDER BY position`, with the cursor's event ID resolved to its position (§18.1).
- **Position** (P4): the at-insert position model (§27.3). The `events` row's autonumber key, `INTEGER PRIMARY KEY AUTOINCREMENT` on D1, is the position. D1 has one writer: each batch runs and commits on its own, so a key is taken inside the batch that commits it, and key order is commit order.
- Subscriptions: CRUD on `subscriptions` table.

### 24.4 PostgresProvider

The provider for containers (§26.4), on PostgreSQL 16 or later. Its stores are tables in one database, the tables of §27 under the sequenced position model (§27.3), and its `UnitOfWork` is a database transaction, so both pipelines get one atomic write (§11.1, §11.2). Three parts have no counterpart on D1:

- the **Sequencer**, which gives events their positions (§24.4.1);
- **leases** in `tarodomain_locks`, so that one replica at a time runs each background job (§24.4.2);
- the **wake-up bus**, the eventual-mode event bus (§24.4.3).

`initialize()` applies the revisions its adapter's migrations have and the database lacks (§27.4); the `migrate` role runs it (§26.4).

#### 24.4.1 Positions: the Sequencer

PostgreSQL runs transactions side by side, and a sequence value is taken at insert, before the commit, so a `BIGSERIAL` key is not in commit order. Positions come from a **Sequencer** instead (P4). This is the sequenced position model (§27.3), and any provider whose database has several writers works this way:

1. An append inserts its events with `position = NULL`. Catch-up does not read them yet.
2. The Sequencer, in one transaction, takes the `event-position` row of the `counters` table with `SELECT ... FOR UPDATE`, reads the committed events with `position IS NULL` in the order they were inserted, gives them the next positions from that counter, stores the new counter value, and commits.
3. The counter row's lock is held until the commit, so Sequencer transactions commit one at a time, in the order of the positions they give. A Sequencer only sees committed events, so every position is given after its event committed, and no reader sees position `p + 1` before `p`.

One Sequencer runs at a time, under a lease. The lease saves work; correctness comes from the counter row's lock, so two Sequencers that overlap after a lease expires still give each event one position, none below a position already given, and commit one after the other.

#### 24.4.2 Leases

**Table:** `tarodomain_locks` (PK: `name`), columns `name`, `holder`, `expires_at` (epoch milliseconds, §27.1).

```
interface LeaseStore:
  acquire(name, holder, ttl) → boolean   // true: this holder holds the lease until now + ttl
  renew(name, holder, ttl) → boolean     // true: still held, now until now + ttl. false: the lease was lost
  release(name, holder) → void
```

- **At SQL level:** `acquire` is `INSERT INTO tarodomain_locks (name, holder, expires_at) VALUES ($1, $2, $3) ON CONFLICT (name) DO UPDATE SET holder = EXCLUDED.holder, expires_at = EXCLUDED.expires_at WHERE tarodomain_locks.expires_at < $4 OR tarodomain_locks.holder = EXCLUDED.holder`, with `$3` = now + ttl and `$4` = now, both in epoch milliseconds, and 1 row affected means acquired. `renew` is `UPDATE tarodomain_locks SET expires_at = $3 WHERE name = $1 AND holder = $2 AND expires_at >= $4`, with 1 row affected meaning still held. `release` is `DELETE FROM tarodomain_locks WHERE name = $1 AND holder = $2`.
- **Leased jobs:** the Sequencer (`sequencer`), the CronDispatcher (`cron-dispatcher`, §18.3), the saga timeout scheduler (`saga-timeouts`, §19.1) and the cleanup job (`cleanup`, §21.1). Every `worker` replica tries each job on an interval; the one holding the lease runs it.
- **A lease saves work; it is not a lock.** A replica that stalls past `expires_at` can run alongside the next holder. Each leased job is correct with two runs overlapping: the Sequencer through the counter row's lock (§24.4.1), catch-up through `processed_events` (§14.2), and the timeout scheduler through the versioned saga save (§9.1).

#### 24.4.3 Wake-up bus

The eventual-mode event bus. After the unit of work commits (§11.2), it sends one message to an SQS FIFO queue for each correlation ID among the committed events. The message wakes a `worker`; it does not carry the events:

```
WakeUp: { correlationId, eventIds: string[] }   // the committed events, in append order
```

- **MessageGroupId** = `correlationId`. SQS hands a group's messages out one at a time, in order, so the events of one business transaction, and of the saga it drives (§13.4), are handled in commit order and never by two workers at once. Different correlation IDs run in parallel.
- **MessageDeduplicationId** = the first event ID, so a resend after a lost answer is dropped.
- **The worker** loads the events from the event store by ID (`loadByIds`, §3.2), dispatches them to its `InMemoryEventBus` as the queue consumer does (§10.5), and deletes the message. On an error the `DeadLetterWriter` decides (§21.2), given the message's `ApproximateReceiveCount`: `retry` → it leaves the message, and SQS delivers it again after the visibility timeout; `dead-lettered` → it deletes the message.
- **The store is the source of truth.** A message holds IDs only, so it stays small and never disagrees with what committed. A lost or failed send is caught up by the CronDispatcher from positions (§18.3).

---

## 25. Builder DSL

### 25.1 TaroDomain.builder()

```ts
TaroDomain.builder()
  .useCloudflare({ env, ctx, provider? })        // or .usePostgres({ url, queueUrl }) / .useLocal() / .useProvider()
  .consistency('eventual', { transport: 'cloudflare_queue' })  // default for all commands
  .snapshotEvery(100)                              // global default
  .aggregate(BankAccount, a => a
    .repository('event_sourced')                   // or 'state'
    .snapshotEvery(100)
    .factory(id => new BankAccount(id))
    .events(AccountOpened, MoneyDeposited))
  .command(OpenAccount, OpenAccountHandler, { consistency: 'strong' })  // override
  .command(DepositMoney, DepositMoneyHandler)     // default → eventual
  .command(TransferMoney, (c, consistency) =>     // factory pattern
    new TransferMoneyHandler(c.resolve(...), ...))
  .projection(c => new BalanceProjection(...))     // factory receives container
  .saga(TransferSaga)                              // must declare steps and stepOf (§13.1), or build() fails
  .events({ AccountOpened: { version: '1.0.0' } })
  .validation({ projectionMode: 'strict' })        // runtime validation
  .skipValidation()                                 // build() runs no FrameworkValidator (§29.1); disableValidation() is the same call
  .build() → Promise<Framework>
```

### 25.2 Framework (built result)

```
class Framework:
  dispatch(command) → Promise<CommandDispatchResult>  // routes to correct pipeline
  fetchHandler() → (Request) → Promise<Response>     // HTTP → command dispatch
  queueHandler() → (MessageBatch) → Promise<void>      // queue consumer
  scheduledHandler() → (ScheduledEvent) → Promise<void>  // cron + timeout
  getConsistencyFor(commandClass) → ConsistencyMode
  di: Container
  eventStore: EventStore
  eventBus: EventBus
  strongEventBus, eventualEventBus: EventBus
  commands: CommandRegistry
  cron: CronDispatcher | null
```

---

## 26. Entry Points

### 26.1 CloudflareWorker

```
class CloudflareWorker:
  constructor(framework: Framework)
  get export() → { fetch, queue, scheduled }
```

- `fetch`: `POST /commands/{commandName}` → command dispatch. Also: `GET /health`, `POST /migrate`.
- `queue`: CF Queue consumer → event dispatch.
- `scheduled`: Cron trigger → cron catch-up + saga timeout + the cleanup job (§21.1).
- **`POST /migrate`** runs `provider.initialize()` (§27.4) and answers `200` with `{ "status": "ok", "revision": <the database's revision> }`, or the error's `toHttpResponse()`. It is open only when the framework was built with a migrate token and the request carries `authorization: Bearer <token>`; otherwise it answers `404`, as for an unknown path.

**HTTP rules**, for every entry point that takes commands (also §26.4):

- **Request:** `POST /commands/{commandName}`, the body a JSON object of the command's business fields (`Content-Type: application/json`). `commandName` is the command's name (§2.2). A name with no registered command is answered `404` with `COMMAND_HANDLER_NOT_REGISTERED`, and a body that isn't a JSON object `400` with `COMMAND_VALIDATION`. These two statuses are set by this rule, not by the code's category, and, being 4xx, the body includes `context` (§22.3): `{ commandName }` for the first. Any other path or method is `404`, with an empty body.
- **Status:** `200` for `processed` and `duplicate` alike. Any other error is its `toHttpResponse()` (§22.3), with its category's status.

- **Correlation:** the `x-request-id` header sets the command's `correlationId` (§28.2); it must be a UUID (`INVALID_COMMAND_CORRELATION_ID`). Without it the command gets a fresh one, a new trace root (§2.1).
- **Command ID:** the `x-command-id` header sets the command's `id`; it must be a UUID (`INVALID_COMMAND_ID`). Without it the command gets a fresh UUIDv7, and a client that resends the request sends a new command. A client that may retry sends the header, with the same value on every try.
- **Answer:** the `CommandDispatchResult` (§4.2) as JSON, with `"status": "processed"` the first time. A repeated `x-command-id` is answered `200` with `"status": "duplicate"` and the stored result of the first run: the same `commandId` and `events` (§14.1, P5). A repeat is never an error answer.

### 26.2 AwsLambda

Moved to Appendix A.2, not maintained. For AWS, use the containers of §26.4.

### 26.3 Project Templates

- `generateCloudflareWorkerTs()` → `worker.ts` content.
- `generateWranglerToml()` → `wrangler.toml` content (D1, Queue, Cron bindings).
- `generateDockerfile()` → the one image of §26.4.
- `generatePackageJson()`, `generateTsConfig()`.

### 26.4 Containers

One image runs every part of an application. Its **role** says which, from the first argument or, without one, the `TARODOMAIN_ROLE` environment variable. With neither, or a role not in this table, the process exits with a non-zero code before starting anything:

| Role | Runs | Exits |
|---|---|---|
| `api` | The HTTP server: `POST` command dispatch, with the same `x-request-id`, `x-command-id` and answer rules as §26.1, and `GET /health`. | Never |
| `worker` | Long-polls the wake-up queue and dispatches events (§24.4.3). On intervals, under leases (§24.4.2): the Sequencer, the CronDispatcher, the saga timeout scheduler and the cleanup job (§21.1). Serves `GET /health`. | Never |
| `migrate` | `provider.initialize()`: applies the revisions its adapter's migrations have and the database lacks, recording each in `schema_revision` (§27.4). | `0` when done, non-zero on failure |

```
class ContainerEntryPoint:
  constructor(framework: Framework)
  run(role: 'api' | 'worker' | 'migrate') → Promise<void>
```

- **`GET /health`:** `200` with `{ "status": "ok", "role": "<role>" }` when the database answers, `503` with `"status": "unavailable"` when it doesn't. It runs no migration and takes no lease.
- **Port:** the `PORT` environment variable, default `8080`. The `worker` serves only `/health`: any other request gets `404`, and no command is dispatched.
- **Deploying:** run `migrate` once per release, before the new `api` and `worker` replicas start. Any number of `api` and `worker` replicas may run: the lease decides which worker runs each background job, and FIFO message groups keep one correlation ID on one worker at a time.
- **Wake-up queue:** an SQS FIFO queue, one message group per correlation ID (§24.4.3). Set its visibility timeout above the longest event handling, so a message is not handed to a second worker while the first still has it.

---

## 27. Database Schema

The tables are defined by [`schema/model.json`](schema/model.json), the same for every database. Each column has a **kind** (§27.2), not a database type; tables, columns, keys and indexes have the names given there, so every adapter's queries name the same things. Each provider's adapter owns the rest: a type of its database for each kind, its migrations, and its stores. [`schema/README.md`](schema/README.md) is the guide to writing an adapter. This section summarizes the model; where it and `model.json` differ, `model.json` is right.

The SQL directories `schema/d1/`, `schema/sqlite/` and `schema/postgres/`, and `schema/columns.json`, are deprecated: they give these tables for those three databases, and stay until every port's adapters ship their own migrations.

### 27.1 Tables (12 total)

Every table's name starts with `tarodomain_` (`tarodomain_events`, `tarodomain_sagas` …); the rest of this spec drops the prefix. Columns are listed in order; *r2* marks the ones revision 2 adds, *r4* the key revision 4 changes. *at-insert* and *sequenced* are the position models (§27.3).

| # | Table | Purpose | Columns | Primary key | Other keys and indexes |
|---|---|---|---|---|---|
| 1 | `events` | Append-only event log, with each event's stream and position | `seq` (sequenced), `position`, `event_id`, `stream_id`, `stream_category`, `stream_version`, `event_type`, `event_version`, `causation_id`, `correlation_id`, `command_causation_id`, `data`, `metadata`, `occurred_at` | at-insert: `position`. sequenced: `seq` | UNIQUE `event_id`; UNIQUE `(stream_id, stream_version)`; UNIQUE `position` (sequenced); index `(stream_category, position)`; index `(correlation_id, position)` at-insert, `(correlation_id, seq)` sequenced; index on `seq` where `position` is null (sequenced) |
| 2 | `streams` | Stream metadata | `stream_id`, `version`, `created_at`, `updated_at` | `stream_id` | |
| 3 | `snapshots` | Aggregate state cache | `source_uuid`, `source_version`, `source_type`, `data`, `metadata`, `created_at` | `(source_uuid, source_type, source_version)` *r4* | |
| 4 | `subscriptions` | Persistent cursor | `subscription_name`, `stream_id`, `last_seen`, `last_position`, `created_at`, `failed_event_id`, `failed_attempts` | `subscription_name` | |
| 5 | `processed_events` | Projection/saga idempotency | `handler_name`, `handler_instance` (`''` for none), `event_id`, `processed_at` | `(handler_name, handler_instance, event_id)` | index `processed_at` |
| 6 | `sagas` | Process manager state | `saga_type`, `saga_id`, `correlation_id`, `state`, `status`, `current_step`, `failure_reason`, `started_at`, `updated_at`, `completed_at`, `version` *r2*, `compensations` *r2* | `(saga_type, saga_id)` | index `correlation_id`; index `(status, updated_at)` |
| 7 | `dead_letters` | Failed message quarantine | `id`, `handler_name`, `event_id`, `event_type`, `payload`, `error_code`, `error_message`, `attempts`, `created_at` | `id` (autonumber) | index `(event_id, handler_name)` |
| 8 | `processed_commands` | Command deduplication | `command_id`, `command_type`, `handler_name`, `processed_at`, `result` *r2* | `command_id` | index `processed_at` |
| 9 | `counters` | Named counters (sequenced) | `name`, `value` | `name` | |
| 10 | `locks` | Leases for background jobs (§24.4.2) | `name`, `holder`, `expires_at` | `name` | |
| 11 | `schema_revision` | Which revisions a database is at (revision 3, §27.4) | `revision`, `applied_at` | `revision` | |
| 12 | `schema_migrations` | Which of its migrations the adapter's tool has applied | the migration tool's | the migration tool's | |

- **`events`** holds the stream mapping too: `(stream_id, stream_version)` is unique, which is how a stale writer is caught (§7.3). There is no `stream_events` table. `position` is the event's place in the order reads see events (§3.1, P4): given after its commit, above every position before it. §27.3 says how it is given.
- **`counters`** has one row, `event-position`, the Sequencer's counter; revision 2 adds it. A store under the at-insert model has no Sequencer and no `counters` table.
- **`locks.expires_at`** is epoch milliseconds, not a timestamp.
- **`sagas`**: `version` starts at 1 (§9.1); `compensations` is the stack as a JSON array of step names, `[]` when empty (§9.2). A saga saved before revision 2 gets version 1 and an empty stack. `current_step` is not nullable, so `''` stores a `currentStep` of null (§9.2), as `''` stores no `handler_instance`.
- **`processed_commands.result`** is the first run's result as JSON (§14.1); null on marks written before revision 2.
- **`schema_revision`** has one row per revision applied (§27.4).
- **`schema_migrations`** is kept by the adapter's migration tool, under that tool's name and columns: Cloudflare's wrangler keeps `d1_migrations`, sqlx keeps `_sqlx_migrations`. It is not in `model.json`, and no other adapter reads it: `schema_revision` is what they read.

### 27.2 Kinds

Every column has one of seven kinds. An adapter stores each kind in a type of its database that keeps the kind's rule; [`schema/README.md`](schema/README.md) gives the types the D1, SQLite, PostgreSQL and Serverpod adapters use, as examples.

| Kind | Columns | Rule |
|---|---|---|
| `uuid` | `event_id`, `causation_id`, `correlation_id`, `command_causation_id`, `saga_id`, `source_uuid`, `command_id`, `last_seen`, `failed_event_id`, and `processed_events.event_id`, `dead_letters.event_id` | A UUID (§28). Stored or compared as text: lower case with hyphens, 36 characters |
| `text` | names, types, `stream_id`, `status`, `current_step`, `failure_reason`, `holder` … | A UTF-8 string of any length. `''` is a value, distinct from null |
| `int64` | versions, positions under the sequenced model, counts, `counters.value`, `schema_revision.revision` | A signed 64-bit integer |
| `autonumber` | `events.position` (at-insert), `events.seq` (sequenced), `dead_letters.id` | An `int64` the database gives on insert, greater than every one given before in that table, never reused, even after a rollback or a delete. Gaps are allowed. It is always the whole primary key |
| `timestamp` | `occurred_at`, `created_at`, `updated_at`, `processed_at`, `started_at`, `completed_at`, `applied_at` | An instant in UTC, written with milliseconds. Stored as text: ISO 8601 with milliseconds and `Z` (`2026-12-04T09:30:00.000Z`), so text order is time order |
| `epoch_ms` | `locks.expires_at` | An `int64` of milliseconds since 1970-01-01T00:00:00Z |
| `json` | `data`, `metadata`, `state`, `payload`, `result`, `compensations` | A JSON document. Stored as text or in a JSON type; whitespace and key order need not be kept, so a reader compares parsed values |

A column's default, where it has one, is a value of its kind: `0`, `1`, `''` or `[]`. A partial index (`events` on `seq` where `position` is null) indexes only the rows its condition holds for; a database without partial indexes indexes every row.

### 27.3 Position Models

How a store gives events their positions (§3.1, P4) decides two tables' shape, so every store declares one of two models:

- **at-insert**: one writer at a time, so insert order is commit order. `events.position` is the autonumber primary key, and there is no `seq`, no Sequencer and no `counters` table. D1 (§24.3).
- **sequenced**: several writers, so an autonumber key is taken before its commit and is not in commit order. `events.seq` is the autonumber primary key, in insert order; `position` is null until the Sequencer gives it from the `event-position` row of `counters`, which it locks while it does (§24.4.1). PostgreSQL and SQLite.

### 27.4 Revisions and Migrations

The tables change by **revisions**, numbered from 1. `model.json` lists them, the table or column each adds, and how rows saved before it are filled in:

| Revision | Spec | Adds | Rows saved before it get |
|---|---|---|---|
| 1 | 1.0.0 | Every table and column not marked otherwise | |
| 2 | 2.0.0 | `sagas.version`, `sagas.compensations`, `processed_commands.result`; under the sequenced model, the `event-position` row of `counters` | `version` 1, `compensations` `[]`, `result` null; the counter at the highest position, or 0 |
| 3 | 2.2.0 | `schema_revision` | a row for each of revisions 1, 2 and 3 |
| 4 | 2.2.0 | `source_type` in the `snapshots` primary key (§8.2) | every snapshot kept, under the new key |

- **An adapter's migrations** apply the revisions in order, each once, and insert the revision's row into `schema_revision` in the same transaction as its change. A database's revision is its highest row. A released migration never changes: a database that has applied it won't apply it again, so a change would reach new databases only. A fix is the adapter's next migration.
- **`initialize()`** (§24.1) applies the revisions the adapter has and the database lacks.
- **Joining a database:** an adapter that finds tables it did not create, by any adapter in any language, reads `schema_revision` and checks the tables against `model.json` through its own map from kind to type before it starts. A revision newer than it knows, or a table, column, key or type that differs, stops it with `SCHEMA_MISMATCH`, naming the table and column. A database with TaroDomain tables and no `schema_revision` table is from before revision 3: it is at revision 2 when `sagas.version` exists, and at 1 otherwise. The adapter checks it at that revision, and revision 3's migration then inserts the rows for 1, 2 and 3. Two adapters can share a database when their maps and position models agree; otherwise each needs its own.

---

## 28. Causation & Correlation

### 28.1 Envelope Fields

Every `DomainEvent` and `Command` carries:

| Field | Purpose |
|---|---|
| `correlationId` | End-to-end trace ID. Shared by all events/commands in one business transaction. |
| `causationId` | What caused this. Points to the ID of the parent command or event. `null` for root. |

### 28.2 Propagation Chain

```
HTTP Request (x-request-id: corr-001)
  → Command: id=cmd-001, correlationId=corr-001, causationId=null
    → Event: id=evt-001, correlationId=corr-001, causationId=cmd-001
      → Saga: sagaId=corr-001
        → Command: id=cmd-002, correlationId=corr-001, causationId=evt-001
          → Event: id=evt-002, correlationId=corr-001, causationId=cmd-002
            → Saga: continueWhen
              → Command: id=cmd-003, correlationId=corr-001, causationId=evt-002
                → Event: id=evt-003, correlationId=corr-001, causationId=cmd-003
                  → Saga: completedWhen → COMPLETED
```

All events share `correlationId = corr-001`. `causationId` links each event to its cause. `corr-001`, `cmd-001`, `evt-001` … stand for UUIDs: a real `x-request-id` must be one (§26.1).

### 28.3 CorrelationTrace

Utility for debugging — loads all events by `correlationId` and builds a causation tree:

```
CorrelationTrace.trace(eventStore, correlationId) → CorrelationTraceEntry[]
CorrelationTrace.buildTree(entries) → CausationTreeNode
CorrelationTrace.formatTree(tree) → string  // human-readable
```

```
CorrelationTraceEntry: { eventId, eventType, streamId, position, causationId, commandCausationId, occurredAt }   // loadByCorrelationId, in position order
CausationTreeNode: { kind: 'root' | 'command' | 'event', id, eventType?, children: CausationTreeNode[] }
```

- `trace` returns the correlation ID's events, one entry each.
- `buildTree` returns a `root` node whose `id` is the correlation ID. Each distinct `causationId` of the entries is a `command` node with that ID, since an event's cause is the command that raised it. A command node hangs under the `event` node whose ID is its events' `commandCausationId`, or under the root when that is null or not among the entries. Each event hangs under its command node, or under the root when its `causationId` is null. Children are in the position order of their first event.
- `formatTree`'s text is for people and has no fixed form.
---

## 29. Validation

### 29.1 Startup Validation (G6)

`FrameworkValidator` runs during `build()`:

- No duplicate aggregate/command/saga/projection registrations, and no event type registered twice. `build()` reports these, whatever registration call came first.
- State-mode aggregates have `stateRepositoryFactory`.
- Sagas have at least one `startsWhen` handler.
- Sagas declare `steps`, and every event a `continueWhen`, `compensateWhen` or `completedWhen` handler takes has a step in `stepOf` (§13.1). A saga type that breaks this fails the build with `SAGA_STEPS_UNDECLARED`, not a warning (P9).
- A saga type's `compensationWindow` is longer than its timeout (§13.1). One that isn't fails the build with `INVALID_CONFIGURATION` (P20).
- Projections have at least one `on[EventName]` handler.
- All referenced event types are registered in `EventRegistry`.

Every check above is an error. The issue codes: a duplicate event type `DUPLICATE_EVENT_REGISTRATION`; any other duplicate registration `INVALID_CONFIGURATION`; a state-mode aggregate without its factory `MISSING_DEPENDENCY`; a saga without `startsWhen` `INVALID_CONFIGURATION`; undeclared steps `SAGA_STEPS_UNDECLARED`; a short `compensationWindow` `INVALID_CONFIGURATION`; a projection without a handler `INVALID_CONFIGURATION`; an unregistered event type `UNKNOWN_EVENT_TYPE`. The one warning: an event type registered but used by no aggregate, projection or saga.

**Errors** → `build()` checks everything first, then throws one error listing every issue, each with its own code and the registration it is about. The error's code is the issues' code when they all share one (`SAGA_STEPS_UNDECLARED` when that is the only fault), otherwise `INVALID_CONFIGURATION`.
**Warnings** → logged (non-blocking).

### 29.2 Runtime Validation (G8)

`DispatchGuard` validates at dispatch time:

- `validateCommand(command)` — handler exists, else `COMMAND_HANDLER_NOT_REGISTERED`.
- `validateEvent(event)` — event type registered, else `UNKNOWN_EVENT_TYPE`.
- `validateProjectionDispatch(projectionName, event)` — projection has handler (configurable): `skip` (the default, as §12.1 does) skips and marks the event; `warn` does so and logs a warning; `strict` throws `MISSING_EVENT_HANDLER`, which is not retryable, so the event is dead-lettered (§21.2).

### 29.3 Type-Level Helpers (G7)

Pure TypeScript types (no runtime):

- `defineEvents(...names)` → typed tuple.
- `ProjectionOf<TEvents>` → optional `on[EventName]?` methods.
- `SagaOf<TEvents>` → optional `startsWhen`/`continueWhen`/`compensateWhen`/`completedWhen` methods.
- `RequiredProjectionOf<TEvents>` → required methods (enforces all).

---

## 30. Glossary

| Term | Definition |
|---|---|
| **Aggregate** | Cluster of domain objects treated as a single unit. Root is the `AggregateRoot`. |
| **AggregateRoot** | Entry point to an aggregate. Only object that can raise domain events. |
| **Append-only** | Events are never modified or deleted. Only new events are appended. |
| **Causation ID** | UUID linking an event to the command/event that caused it. |
| **Command** | Intent to change state. Can be rejected. |
| **Compensation** | Undo logic for a saga step. Executed in reverse order (LIFO). |
| **Consistency (strong)** | All changes atomic within a transaction. Read-after-write guaranteed. |
| **Consistency (eventual)** | Changes propagate asynchronously. Projections may lag briefly. |
| **Correlation ID** | End-to-end trace ID shared by all events in a business transaction. |
| **CQRS** | Command Query Responsibility Segregation. Writes (commands) and reads (queries) separated. |
| **Dead Letter Queue** | Store for events that failed processing after exhausting retries. |
| **Domain Event** | Immutable record of something that happened in the domain. |
| **Event Sourcing** | Persisting state as a sequence of events. State reconstructed by replaying. |
| **Event Store** | Append-only log of all domain events. |
| **Event Bus** | Mechanism for dispatching events to handlers (sync or async). |
| **GSI** | Global Secondary Index (DynamoDB). Used for non-key access patterns. |
| **Idempotency** | Processing the same message twice produces the same result. |
| **Lease** | A time-limited claim, in `tarodomain_locks`, that one replica runs a background job. Saves work; correctness never depends on it (§24.4.2). |
| **Optimistic Concurrency** | Check version before update. If mismatch, throw and retry. |
| **Kind** | A column's type in §27, the same for every database: an adapter maps each kind to a type of its database (§27.2). |
| **Position** | An event's place in read order, given after its append commits and above every position given before (§3.1). Catch-up reads by position, never by event ID. |
| **Position model** | How a store gives positions: at-insert, with one writer, or sequenced, by a Sequencer (§27.3). |
| **Process Manager** | Long-running coordinator (saga). Reacts to events, dispatches commands. |
| **Projection** | Read model builder. Consumes events, updates query-optimized tables. |
| **Repository** | Abstraction for loading/saving aggregates. |
| **Saga** | Long-running business process coordinated via events and commands. |
| **Schema revision** | A numbered change to the tables of §27, recorded in `schema_revision` once applied (§27.4). |
| **Sequencer** | The job that gives committed events their positions under the sequenced position model: PostgreSQL's (§24.4.1, §27.3). |
| **Snapshot** | Cached aggregate state at a specific version. Speeds up replay. |
| **Stream** | Sequence of events for a specific aggregate. Identified by `stream_id`. |
| **Subscription** | Persistent cursor tracking which events a handler has processed. |
| **UnitOfWork** | Transaction boundary. Collects writes, commits atomically. |
| **Upcaster** | Function that transforms old event version to newer version on read. |
| **UUIDv7** | Time-ordered UUID. Lexicographically sortable = chronological. |
| **Value Object** | Object defined by its value, not identity. Immutable. |

---

## Appendix A. DynamoDB and Lambda (not maintained)

**Not maintained.** These sections describe the `AwsProvider` (DynamoDB, `SqsEventBus`) and the Lambda entry point as they were before v2.0. They are kept for reference only: no port is required to offer them, the conformance features don't run against them, and the v2.0 fixes are not specified for them.

- **P4 has no clean fix here.** DynamoDB has no global commit order: no key, counter or stream gives each committed event a position that a reader can trust not to be passed by a later commit. `loadAll` stays ordered by event ID, and an event can still be stranded behind a cursor.
- **P3:** `createUnitOfWork()` returns null, so the append and the repeat mark are two writes.
- **Instead:** for AWS, use the `PostgresProvider` (§24.4) with the container entry points (§26.4) and SQS FIFO.

### A.1 DynamoDbEventStoreAdapter (was §24.4)

- `appendToStream`: `TransactWriteItems` (max 25 items — 1 stream update + 2N event items).
- `loadStream`: `Query(stream_events, PK=stream_uuid, SK>fromVersion)` + `BatchGetItem(events)`.
- `loadAll`: `Query(events, GSI=all-events-index, PK="ALL", SK>lastSeen)`. Ordered by event ID, so this adapter keeps P4 (§3.1).
- Conditional writes: `ConditionExpression: 'stream_version = :expected'`.
- TTL: native DynamoDB TTL on `processed_events`, `processed_commands`, `dead_letters`.

### A.2 AwsLambda

```
class AwsLambda:
  constructor(framework: Framework)
  apiHandler: (APIGatewayEvent) → APIGatewayResult
  queueHandler: (SQSEvent) → void
  scheduledHandler: (EventBridgeEvent) → void
```

### A.3 DynamoDB Schema (was §27.3)

- `events`: PK=`event_id`, GSIs for `all-events-index`, `correlation-id-index`, `causation-id-index`, `event-type-index`.
- `streams`: PK=`stream_uuid`, `stream_version` attribute.
- `stream_events`: PK=`stream_uuid`, SK=`stream_version` (number), GSI=`event-id-index`.
- `sagas`: PK=`saga_key` (type#id), GSIs for `status-updated-index`, `correlation-id-index`.
- TTL: `expires_at` attribute (epoch seconds) on `processed_events`, `processed_commands`, `dead_letters`.
- `TransactWriteItems` for atomic appends (max 25 items).
