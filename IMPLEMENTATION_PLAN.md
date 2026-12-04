Spec plan
Repo: tarodomain. Every fix lands here first, so this plan runs before the ports. It ends with tag v2.0.0, which every port then moves its spec/ submodule to.
Phase S1 · TLA-ID models
Step S1.1 · TLA-ID toolchain
Files: tla-id/Makefile, tla-id/cek.sh, tla-id/.gitignore, tla-id/README.md, .github/workflows/tla-id.yml
[x] make cek transpiles every .tlaid model, and runs TLC on each of its configs
[x] Naming rule: X.tlaid has X.cfgid, which must pass, and may have X_bug.cfgid, which must find a counterexample. make cek fails when either expectation breaks
[x] The Makefile pins the TLA-ID compiler and TLC versions
[x] The workflow runs make cek on every push and pull request
[x] README: running one model, and reading a counterexample
Step S1.2 · P1 model: lost saga update
Files: tla-id/SagaSave.tlaid, tla-id/SagaSave.cfgid, tla-id/SagaSave_bug.cfgid
[x] Rewrite October's model #1 in TLA-ID: two workers load one saga, each handles a different event, both save
[x] A constant switches the save between today's upsert (§9.1) and a versioned save, where a conflict reloads and retries
[x] SagaSave_bug.cfgid (upsert) finds the lost update (P1)
[x] SagaSave.cfgid (versioned) passes "every event marked processed is reflected in the saga" (P1)
Step S1.3 · P2 model: saga step runs twice
Files: tla-id/SagaStep.tlaid, tla-id/SagaStep.cfgid, tla-id/SagaStep_bug.cfgid
[x] Rewrite model #2: commands sent before the saga is saved, a crash between, then redelivery
[x] _bug (a fresh UUIDv7 per delivery) finds the step running twice (P2)
[x] The fixed config (IDs derived from saga type, saga ID, event ID and index) passes "each saga step runs at most once" (P2)
Step S1.4 · P3 model: the repeat mark
Files: tla-id/RepeatMark.tlaid, tla-id/RepeatMark.cfgid, tla-id/RepeatMark_bug.cfgid
[x] New model: append, mark and publish as separate steps, a crash allowed between any two, and the client retrying
[x] _bug (append and mark as two writes) finds a command applied twice (P3)
[x] The fixed config (one atomic write, publish after commit) passes "a command ID changes state at most once" (P3)
Step S1.5 · P4 model: event stranded behind the cursor
Files: tla-id/Cursor.tlaid, tla-id/Cursor.cfgid, tla-id/Cursor_bug.cfgid
[x] Rewrite model #5: two writers take event IDs in one order and commit in the other, and a reader moves its cursor between the commits
[x] _bug (cursor by event ID) strands an event (P4)
[x] The fixed config (positions in commit order) passes "every committed event is eventually delivered" (P4)
Step S1.6 · P7 model: compensation (#3)
Files: tla-id/Compensation.tlaid, tla-id/Compensation.cfgid, tla-id/Compensation_bug.cfgid, tla-id/Compensation_bug_ids.cfgid, tla-id/Compensation_bug_early.cfgid, tla-id/Compensation_bug_mark.cfgid, tla-id/cek.sh, tla-id/README.md
[x] Model compensation with a crash allowed anywhere: the stack is stored as names, and steps are popped and saved one at a time
[x] Check: every finished step is compensated exactly once, in reverse order, and a crash mid-compensation resumes without repeating a step (P7)
[x] README gets a Findings section: one row per counterexample, with its ID, model, _bug config, the invariant it breaks, and its status. It starts with P1–P5 against the models of Steps S1.2–S1.5
[x] Naming rule: a model may have several bug configs, X_bug.cfgid and X_bug_<name>.cfgid, each of which must find a counterexample
[x] A counterexample here takes the next ID (P8, P9 …): a _bug config that reproduces it, a row in Findings, and the same row in the Problems to fix table on this doc's main tab
[x] Each new ID also gets a spec-text step in Phase S2 and a box in each port's plan, as P1–P6 have
Step S1.7 · P7 model: timeouts (#4)
Files: tla-id/Timeout.tlaid, tla-id/Timeout.cfgid, tla-id/Timeout_bug_fail.cfgid, tla-id/Timeout_bug_claim.cfgid, tla-id/Timeout_bug_late.cfgid, tla-id/Timeout_bug_after.cfgid, tla-id/README.md
[x] Model the timeout scheduler racing a late event for the same saga, and two scheduler runs overlapping after a lease expires
[x] Check: a saga is compensated or failed once, never both, and a late event after the timeout doesn't restart it (P7)
[x] A counterexample is recorded as in Step S1.6: a _bug config, a Findings row, a Problems to fix row, a Phase S2 step and boxes in the port plans
Step S1.8 · P7 model: nested strong-mode commands (#6)
Files: tla-id/NestedStrong.tlaid, tla-id/NestedStrong.cfgid, tla-id/NestedStrong_bug_own.cfgid, tla-id/NestedStrong_bug_retry.cfgid, tla-id/NestedStrong_bug_mark.cfgid, tla-id/README.md
[x] Model a saga dispatching inside the outer command's unit of work, a conflict in the inner command, and the outer retry
[x] Check: nothing from a failed attempt is visible, and the retried attempt doesn't run the saga step twice (P7)
[x] A counterexample is recorded as in Step S1.6, and Findings says which of the S1.6–S1.8 models ran clean
Step S1.9 · P18 model: a strong-mode saga's next step
Files: tla-id/StrongSaga.tlaid, tla-id/StrongSaga.cfgid, tla-id/StrongSaga_bug_order.cfgid, tla-id/StrongSaga_bug_overlay.cfgid, tla-id/README.md
[x] A saga with two steps, in strong mode. Command C1's event E1 starts the saga, which dispatches step 1's command C2. C2 runs nested in C1's unit of work (P15), and its event E2 reaches the saga in the same call, while E1's handling is still in §13.3 step 6. E2's handling dispatches step 2's command C3 the same way, and C3's event E3 completes the saga
[x] StrongSaga_bug_order finds a counterexample: the handler dispatches before it saves (§13.3 steps 6 and 7), so E2 finds the saga not yet saved: no saga at all after the start, which step 4 skips, or a step behind after a later step, which is early (P9). Either way C1 never sees the saga complete (P18)
[x] StrongSaga_bug_overlay finds a counterexample: the handler saves first, but a load inside the unit of work reads only committed rows, as a D1 batch does when nothing keeps its pending rows; E2 misses the save the same way
[x] StrongSaga.cfgid passes: the handler saves first and loads see the unit's own writes. With no other writer, C1's attempt commits with the saga COMPLETED; with one, its conflict reruns the whole attempt (P16)
[x] Findings: a P18 row in tla-id/README.md
Step S1.10 · P20 model: a stuck compensation
Files: tla-id/Timeout.tlaid, tla-id/Timeout.cfgid, tla-id/Timeout_bug_drop.cfgid, tla-id/README.md (the other Timeout_bug configs gain the new constants)
[x] The Timeout model gains a compensation that can fail, retryably or not (MaxCompFails), a compensationWindow that can run out (Window), and the choice of what a run does with a timed-out COMPENSATING saga (OnCompensating). New invariant NoCompensationLost: every finished step is compensated, or named in a SAGA_COMPENSATION_STUCK dead letter
[x] Timeout_bug_drop finds a counterexample: a COMPENSATING saga that times out is failed without its stack being run, as Rust and Go do (P20)
[x] Timeout.cfgid passes with the fix (5,450,016 distinct states), with EndsOnce and the P11–P14 invariants; NoCompensationLost replaces EveryFinishedStepCompensated there. The fixed config does reach a give-up
[x] Findings: a P20 row in tla-id/README.md
Step S1.11 · P20 again: only a pop moves the window
Files: tla-id/Timeout.tlaid, tla-id/Timeout.cfgid, tla-id/Timeout_bug_reclaim.cfgid, tla-id/README.md (the other Timeout_bug configs gain Resume)
[x] Found in the Go port's review of v2.1.0: a COMPENSATING saga is resumed through the timeout handler, whose claim saves it on every run. Every save starts the compensationWindow again, so a compensation that keeps failing retryably is never given up on
[x] The Timeout model gains Resume ("claim", v2.1.0 as written, or "direct", the fix: pop from the version loaded, with no claim and no handler) and the ghost idleSave. New invariant WindowMovesOnlyOnProgress: no save of a saga already COMPENSATING undoes nothing
[x] Timeout_bug_reclaim finds a counterexample: the claim's save of a COMPENSATING saga (P20)
[x] Timeout.cfgid passes with Resume "direct" (2,495,703 distinct states), with every invariant it had, and still reaches a give-up. Every bug config still finds its counterexample
[x] Findings: the P20 row names Timeout_bug_reclaim and WindowMovesOnlyOnProgress
Phase S2 · Spec text
Every step edits README.md and adds its line to CHANGELOG.md.
Step S2.1 · P1: versioned saga save
Files: README.md, CHANGELOG.md
[x] §9.1: save takes expectedVersion (0 for a new saga). A different stored version is OPTIMISTIC_CONCURRENCY, retryable, with sagaType, sagaId and both versions. complete and fail bump the version (P1)
[x] §9.2: SagaRecord.version (P1)
[x] §13.3: on a conflict the handler reloads the saga and handles the event again; derived command IDs make the resent commands duplicates (P1)
[x] CHANGELOG.md is new, with an "Unreleased (v1.1.0)" section
Step S2.2 · P2: derived saga command IDs
Files: README.md, CHANGELOG.md
[x] §2.2 and §13.1: a command a saga creates gets a UUIDv7 derived from "<sagaType>/<eventId>", its index and the event's occurredAt, so a redelivery makes the same IDs (P2)
[x] State the rule the ports already follow: a saga handler is deterministic for a given event and state
Step S2.3 · P3: the repeat mark in eventual mode
Files: README.md, CHANGELOG.md
[x] §11.2 and §14.1: in eventual mode the events and the processed_commands mark are one atomic write (a transaction, or one D1 batch), and the bus publishes only after it commits (P3)
[x] §11.4: a provider offers a unit of work in both modes; eventual mode uses it for the append and the mark only
[x] Remove the caveat that a crash between append and mark runs a command twice
Step S2.4 · P4: positions in commit order
Files: README.md, CHANGELOG.md
[x] §3.1 and §18.1: every event has a position in commit order; a cursor's event ID resolves to its position, and catch-up reads after it (P4)
[x] §24.3: on D1 the position is the AUTOINCREMENT key, since D1 has one writer. On PostgreSQL a Sequencer gives positions to committed events from the event-position counter (P4)
Step S2.5 · P5: answering a repeat
Files: README.md, CHANGELOG.md
[x] §14.1: the mark keeps the first result: the command ID, and each event's ID, type, stream ID and version (P5)
[x] §26.1: a repeated x-command-id is answered 200 with "status": "duplicate" and the stored result (P5)
[x] §22.2: COMMAND_ALREADY_PROCESSED is never an HTTP answer and is not retryable
Step S2.6 · P6: tenant ID (taken back out by S2.18)
Files: README.md, CHANGELOG.md
[x] §2.1, §2.2 and §28.1: an optional tenantId on events and commands, beside correlationId (P6)
[x] §5.5 and §28.2: the ExecutionContext carries it, and every message created inside inherits it (P6)
[x] §26.1: the x-tenant-id header sets it; no header, no tenant (P6)
[x] Say what the framework doesn't do: it records and passes the tenant, and the application enforces access
Step S2.7 · Providers and entry points for v1.1
Files: README.md, CHANGELOG.md
[x] §24.2: the PostgreSQL provider (Sequencer, leases in tarodomain_locks, a wake-up bus) beside D1 and local
[x] §24.4, §26.2 and §27.3: DynamoDB and Lambda move to an appendix marked "not maintained". DynamoDB has no global commit order, so P4 has no clean fix there
[x] §26.4 (new): container entry points. One image with a role (api, worker or migrate), GET /health, and SQS FIFO as the wake-up bus with one message group per correlation ID
Step S2.8 · P7, P8: a stored compensation stack
Files: README.md, CHANGELOG.md
[x] §13.5 and §17.1: the stack is saved with the saga, as step names, oldest first; each name maps to its factory, which is called at compensation time. Remove "NOT persisted — runtime only" (P7)
[x] §9.2: SagaRecord carries the stack (P7). Decided: its own column, sagas.compensations, which Step S3.1's 0002 adds
[x] §13.5: compensateWhen pops one entry, dispatches its commands and saves the saga, then the next; once the stack is empty the saga is FAILED, in the same versioned save (P7)
[x] §2.2 and §13.1: a compensating command's ID is derived from the saga type, the saga ID, the entry's position in the stack, its step name and the command's index, not from the event being handled (P8)
Step S2.9 · P9: an early event is retried
Files: README.md, CHANGELOG.md
[x] §13.3: the handler checks that an event follows the step the saga last saved. An event whose step comes after the next one, or a failure before the saga has saved the step before it, is early: a retryable error, left unacked, so the queue delivers it again (P9)
[x] §9.2 and §13.1: currentStep identifies the step the saga last saved, so the handler can make that check (P9)
Step S2.10 · P10: saga save and mark in one write
Files: README.md, CHANGELOG.md
[x] §13.3 and §14.2: the save that finishes an event and its processed_events mark are one write (a transaction, or one D1 batch), using the unit of work of Step S2.3. The mark's key rejects the write when another run has already marked the event, and the run acks it as a repeat (P10)
[x] Steps 7–9 of §13.3 become one step; complete and fail are part of that write
Step S2.11 · P11, P12: the timeout claims the saga
Files: README.md, CHANGELOG.md
[x] §19.1: when handling the SagaTimeout throws, the scheduler logs the error and leaves the saga as it is; step 3, "if the timeout handler throws, mark the saga FAILED", goes. A saga that ended or moved on after the query is no longer timed out, and one that still is is found by the next run (P11)
[x] §19.1: the no-handler path, sagaStore.fail, is a versioned write with the version the query read, so it can't fail a saga that completed after the query (P11)
[x] §19.1 and §13.3: compensateWhenSagaTimeout first saves the saga COMPENSATING, a versioned write that dispatches nothing, and only then pops the stack. A conflict there means the saga moved on, and the scheduler drops it (P12)
[x] §19.1: the lease saves work but doesn't make the saga correct; two runs overlapping after it expires are safe with the versioned save
Step S2.12 · P13, P14: a late event after the timeout
Files: README.md, CHANGELOG.md
[x] §13.2: COMPENSATING + continueWhen registers the step's compensation and dispatches none of the handler's forward commands; COMPENSATING + completedWhen doesn't complete the saga. The step is compensated with the rest of the stack (P13)
[x] §13.1 step 1 and §13.2: a continueWhen or completedWhen event for a FAILED saga dispatches that step's compensation and nothing else, and the saga stays FAILED. The event is not an error (P14)
Step S2.13 · P15–P17: a nested strong command joins the unit of work
Files: README.md, CHANGELOG.md
[x] §11.1 and §11.4: a command dispatched while a unit of work is active (a saga's command in strong mode) joins it: its pipeline doesn't begin, commit or roll back, and its writes commit with the outer command's or not at all (P15)
[x] §11.1 and §11.5: inside an active unit of work nothing is retried in place. A conflict, in a nested command or in a saga's versioned save, goes up to the outermost withRetry, which rolls the whole attempt back and runs it again (P16)
[x] §11.1 step 3 and §14.1: a nested command's processed_commands mark is written in the unit of work its events are in, so a rolled-back attempt leaves no mark (P17)
[x] §5.5: a nested scope inherits the active unit of work rather than replacing it; say so beside the context storage rule
Step S2.14 · P18: inside a unit of work the saga saves first
Files: README.md, CHANGELOG.md
[x] §13.3: when the handler has joined an active unit of work (a strong command's, §11.1), it finishes the event, the save and the mark of step 7, before it dispatches (step 6). Compensation does the same per entry: it saves the pop, then dispatches the entry's commands. A dispatch that fails rolls the save back with the rest of the unit, so the reason to dispatch first doesn't apply there (P18)
[x] §11.4: a read inside a unit of work sees the unit's own writes. A transaction already does. On D1, whose writes wait in one batch until the commit, the unit of work keeps each saga row it holds, and sagaStore.load reads that row before the database; the next save expects the held row's version (P18)
[x] §13.3 Early events: inside a unit of work an event is no longer early because of the nesting. One that still is fails the command, and the outermost withRetry doesn't retry it, since it retries only conflicts (§11.5)
Step S2.15 · P19: an early event waits for a while, not forever
Files: README.md, CHANGELOG.md
[x] §13.1: each saga type has earlyEventWindow, default 15 minutes, set beside steps and stepOf (P19)
[x] §13.3 Early events: an early event is retried only while now − event.occurredAt is under the window. After that the handler dead-letters it (§21.1) with code SAGA_EVENT_EARLY and acks it, unmarked, so a replay of the dead letter handles it once the step before it is saved (P19)
[x] §18.3: catch-up moves its cursor past a dead-lettered early event instead of stopping at it, so one saga can't hold up the subscription (P19)
[x] §10.5: the window must be longer than a crashed handling of the step before takes to be redelivered, and the queue's own retry limit and delay must last it, or the platform drops the message first (on Cloudflare Queues, max_retries and retry_delay)
[x] §13.3: a saga left waiting on a dead-lettered event is ended by its timeout (§19.1). A replay after that finds it compensating or failed and handles the event as a late step (P13, P14)
Step S2.16 · P14: a late step's commands get IDs of their own
Files: README.md, CHANGELOG.md
[x] §2.2: a third derivation, for the commands that undo a late step on a FAILED saga: name = "<sagaType>/<sagaId>/late/<stepName>/<index>", and bytes 0–5 the saga's startedAt. It names no stack position, so no port has to count positions from 1 to stay clear of a real entry (P14)
[x] Test vector: the compensating command's inputs, with late in place of compensate/1 → 019b76da-a800-76ae-bbae-7d0b71e24743
[x] §13.2 Undone: the IDs are derived for a late step (§2.2), no longer "at position 0"
Step S2.17 · v2.0.0: declared steps checked, breaking changes listed
Files: README.md, CHANGELOG.md
[x] §13.1 and §25: building the app fails with a configuration error, SAGA_STEPS_UNDECLARED, when a saga type has no steps, or when an event that one of its continueWhen, compensateWhen or completedWhen handlers takes has no step in stepOf. The starting event and SagaTimeout need none. §22.2 lists the code (P9)
[x] CHANGELOG: "Unreleased (v1.1.0)" becomes "Unreleased (v2.0.0)", with a Breaking section first: saga types declare steps and stepOf (P9); the saga store's save is versioned and carries the compensation stack, so SagaRecord and SagaSaveInput change (P1, P7); schema 0002 (Schema); a repeated command answers 200 duplicate, not 409 (P5); a nested strong command joins the unit of work (P15)
[x] README: the version line, and "v1.1" in Appendix A's note, become v2.0; Step S4.5 releases v2.0.0
Step S2.18 · P6 dropped: the tenant comes back out
Files: README.md, CHANGELOG.md
[x] Revert the spec text of S2.6 (1aba4ad): §2.1, §2.2 and their serialized forms lose tenantId and tenant_id, and the metadata row loses "A tenant goes in tenantId, not here"; §5.2 and §5.5 carry only the correlation and causation IDs; §13.1 and §19.2 set no tenant on a saga's commands or its SagaTimeout; SagaSaveInput loses tenantId (P6)
[x] §26.1 and §26.4: no x-tenant-id header
[x] §27 and §28: no tenant_id column and no tenant section. The framework doesn't know what a tenant is (P6)
[x] CHANGELOG: the tenant leaves the Breaking list and the S2.6 line goes. README's version line is back to 2.0.0, and v2.0.1's cek.sh fix joins v2.0.0, since both tags are taken back (Step S4.7)
Step S2.19 · P20: a stuck compensation is resumed, then given up on
Files: README.md, CHANGELOG.md
[x] §13.1: each saga type has compensationWindow, by default the longer of 24 hours and twice its timeout (§19.3). One no longer than the timeout fails the build with INVALID_CONFIGURATION, and §29.1 lists the check (P20)
[x] §19.1: a timed-out COMPENSATING saga inside its window gets a SagaTimeout, which resumes its stack; each pop is saved, so a saga that makes progress is never given up on. A retryable error leaves the saga for the next run, as before (P11)
[x] §19.1 Giving up: past the window, or at once on a non-retryable error, the scheduler reloads the saga and, if it is still RUNNING or COMPENSATING, fails it with reason compensation-stuck (a versioned write with the reloaded version) and writes a SAGA_COMPENSATION_STUCK dead letter in the same unit of work. fail keeps the unrun steps in compensations. A conflict, or a saga that has ended, is left as it is (P20)
[x] §22.2: SAGA_COMPENSATION_STUCK is a domain code, not retryable (21 domain codes)
[x] §21.2: replaying a SAGA_COMPENSATION_STUCK entry runs the steps still on the stack, newest first, a versioned pop each; the saga stays FAILED
[x] CHANGELOG: an "Unreleased (v2.1.0)" section with the P20 line
Step S2.20 · P20 again: a compensating saga is resumed without a claim
Files: README.md, CHANGELOG.md
[x] §19.1 step 2: a timed-out COMPENSATING saga inside its window is resumed whether or not its saga type has compensateWhenSagaTimeout. The SagaTimeout pops from the version the query read, with no claim and without that handler, so only a pop saves the saga and the window can run out. Steps 2.3–2.5, the handler or fail('timeout'), are for a RUNNING saga only; a saga type without the handler leaves the stack unrun, with no dead letter (P20)
[x] §13.3 and §19.1 The claim: the claim is for a RUNNING saga. A saga already COMPENSATING holds a late event without one (P13), and a claim would only move updatedAt (P20)
[x] §19.1 Giving up: the dead letter's eventId is the SagaTimeout's, or a new one when none was dispatched
[x] CHANGELOG: an "Unreleased (v2.1.1)" section
Phase S3 · Schema files
Step S3.1 · D1 schema
Files: schema/README.md, schema/d1/0001_init.sql, schema/d1/0002_saga_version_result.sql
[x] 0001_init.sql is Rust's crates/tarodomain-cloudflare/migrations/0001_init.sql, byte for byte (Schema)
[x] 0002 adds sagas.version (INTEGER NOT NULL DEFAULT 1) and processed_commands.result (TEXT) (Schema)
[x] 0002 adds sagas.compensations (TEXT NOT NULL DEFAULT '[]'), the stored compensation stack of §9.2 (P7) (Schema)
[x] Check that 0001's events table has an INTEGER PRIMARY KEY AUTOINCREMENT key, the position of §24.3. If it doesn't, 0002 rebuilds events with one, numbering the existing rows in their current order (P4) (Schema)
[x] README: file naming, a released file never changes (only new files are added), and which ports copy which directory
Step S3.2 · SQLite and PostgreSQL schema
Files: schema/sqlite/0001_init.sql, schema/sqlite/0002_saga_version_result.sql, schema/postgres/0001_init.sql, schema/postgres/0002_saga_version_result.sql
[x] The 0001 files are Rust's crates/tarodomain-sqlx/migrations/{sqlite,postgres}/0001_init.sql (Schema)
[x] The 0002 files add the same columns as D1's, in each dialect's types (JSONB for result and compensations on PostgreSQL) (Schema)
[x] SQLite's events key is checked as D1's is. Found: Rust's SQLite and PostgreSQL 0001 already have events.position (NULL until the Sequencer gives it, UNIQUE), seq as the insert-order key, a partial index on the rows WHERE position IS NULL, and the counters table. 0002 adds the event-position row, starting after the highest position; events still NULL get positions from the Sequencer in insert order (P4) (Schema)
Step S3.3 · Machine-readable schema and its check
Files: schema/columns.json, schema/check.py, .github/workflows/schema.yml
[x] columns.json: each table's columns in order, with the type per dialect, nullability, default, the primary key, unique keys and indexes, plus the allowed extras (Serverpod's id) (Schema)
[x] check.py applies each directory to an empty database (SQLite in memory, PostgreSQL 16 as a CI service) and compares the result with columns.json
[x] Every port's schema test reads columns.json through its spec/ submodule. The rule and how the test compares are in schema/README.md; the tests themselves land in each port
Step S3.4 · §27 rewritten
Files: README.md, CHANGELOG.md
[x] §27.1: the eleven tables with columns, keys and indexes, pointing at schema/. stream_events is gone; counters, locks and schema_migrations are defined (Schema)
[x] §27.2: the types per dialect: D1 and SQLite, PostgreSQL, Serverpod (Schema)
Step S3.5 · P6 dropped from the schema
Files: schema/d1/0002_saga_version_result.sql, schema/sqlite/0002_saga_version_result.sql, schema/postgres/0002_saga_version_result.sql, schema/columns.json, schema/README.md
[x] 0002_saga_version_result_tenant.sql becomes 0002_saga_version_result.sql in every directory, without the tenant_id columns (P6) (Schema)
[x] columns.json: no tenant_id, and the renamed files' hashes. The released-file rule doesn't block this: the tags that held the old files are taken back (Step S4.7), and nothing had applied them
[x] python3 schema/check.py --require postgres passes on D1, SQLite and PostgreSQL 16
Step S3.6 · current_step stores a null currentStep as ''
Files: README.md, CHANGELOG.md
[x] §27.1: sagas.current_step is NOT NULL, so '' stores a currentStep of null (§9.2), as '' stores no handler_instance. Making it nullable would rebuild the table on D1 and SQLite (P9) (Schema)
Phase S4 · Shared tests and release
Step S4.1 · Case list
Files: cases/README.md, cases/cases.json
[x] One ID per contract case and replay case, for example saga-store.stale-save-conflicts and replay.p1-two-events-one-saga, each with the § it covers
[x] JSON, so every port reads it with its standard library
[x] README: a port's build fails when a case in the list has no test, or a test names a case that isn't listed
Step S4.2 · Replay cases P1–P4
Files: cases/replay/p1-lost-saga-update.md, cases/replay/p2-step-runs-twice.md, cases/replay/p3-repeat-mark.md, cases/replay/p4-stranded-event.md
[x] Each file is its TLA-ID counterexample written as test steps: the actors, each step in order, the crash or late commit, and the result the fix must give
[x] Each case's ID is in cases.json
Step S4.3 · Conformance features
Files: conformance/features/bank.feature, conformance/features/repeat.feature, conformance/features/catch-up.feature
[x] Bank: open, deposit, transfer, a failed transfer that compensates, and the balance read model
[x] Repeat: the same x-command-id twice gives 200, duplicate and the first result (P5)
[x] Catch-up: events committed out of order all reach the read model (P4)
[x] Scenarios are tagged @strong or @eventual
Step S4.4 · Conformance runner
Files: conformance/package.json, conformance/cucumber.mjs, conformance/steps/http.steps.ts, conformance/README.md
[x] Cucumber.js; settings BASE_URL and MODE (strong or eventual), which pick the scenarios
[x] Eventual checks poll for up to 10 s until the read model catches up
[x] README: what every port's bank example serves: POST /commands/{name}, GET /balances/{accountId}, GET /trace/{correlationId}, GET /health
Step S4.5 · Release v2.0.0
Files: README.md, CHANGELOG.md
[x] Version line to v2.0.0, and the changelog dated
[x] make cek, the schema check and the case list are green in CI
[x] Tag v2.0.0
Step S4.6 · P6 dropped from the shared tests
Files: cases/cases.json, conformance/features/tenant.feature (deleted), conformance/steps/http.steps.ts, conformance/README.md
[x] cases.json: the five tenant cases go, and four others lose tenantId from their summary and P6 from their problems
[x] tenant.feature goes, with its steps and the x-tenant-id header in the runner; the trace endpoint's events and sagas carry no tenantId
[x] python3 cases/check.py and the runner's npm run check pass
Step S4.7 · Take back v2.0.x and release v2.0.0 again
Files: none (tags)
[x] Delete tags v2.0.0 (927fd37) and v2.0.1 (8efa2e4); nothing had pinned them
[x] Tag v2.0.0 again, without the tenant
[ ] Every port pins spec/ to the new v2.0.0; a clone that fetched the old tags needs git fetch --tags --force
Step S4.8 · P20 in the shared tests
Files: cases/cases.json, cases/check.py, cases/README.md
[x] cases.json: timeout.resumes-compensating, timeout.gives-up-past-window, timeout.gives-up-on-fatal-error, timeout.give-up-leaves-moved-saga, saga.compensation-window, dead-letters.replay-compensation-stuck, and replay.p20-stuck-compensation (Timeout, Timeout_bug_drop). timeout.throw-leaves-saga now says a retryable error, and names P20 too
[x] check.py and the README know P20; python3 cases/check.py passes (126 cases)
Step S4.9 · Release v2.1.0
Files: README.md, CHANGELOG.md, cases/cases.json, conformance/package.json
[x] Version line, the case list's version and the runner's package to 2.1.0, and the changelog dated
[x] make cek (Timeout with P20), the schema check and the case list pass
[ ] Tag v2.1.0, pushed from the owner's clone; then each port moves spec/ to it with its P20 step
Step S4.10 · P20 again in the shared tests
Files: cases/cases.json
[x] New cases timeout.resume-saves-only-on-pop and timeout.compensating-without-handler-resumed. timeout.resumes-compensating says no claim and no handler; timeout.claims-first and timeout.no-handler-versioned-fail are for a RUNNING saga
[x] replay.p20-stuck-compensation runs Timeout_bug_reclaim too
[x] python3 cases/check.py passes (128 cases)
Step S4.11 · Release v2.1.1
Files: README.md, CHANGELOG.md, cases/cases.json, conformance/package.json
[x] Version line, the case list's version and the runner's package to 2.1.1, and the changelog dated. A patch: it fixes v2.1.0's P20 rule and adds no setting
[x] make cek (Timeout with Resume "direct"), the schema check and the case list pass
[ ] Tag v2.1.1, pushed from the owner's clone; ports move spec/ to it
Step S4.12 · Every case as a scenario
Files: conformance/features/*.feature (new: one per area of cases.json), cases/check.py, cases/README.md, conformance/README.md
[x] Every case of cases.json is one Gherkin scenario in conformance/features/, tagged with its case ID and nothing the runner selects (no @strong or @eventual), so the runner skips it
[x] check.py fails when a case has no scenario or two, a scenario names two cases, or a case tag isn't listed
[x] check.py loses its --tested port mode: the spec checks only itself, and each port compares its tests with the scenarios in its own build
[x] cases/README.md: a port's build checks its tests against the scenarios
[x] python3 cases/check.py passes (128 cases, each with a scenario, 22 new feature files); the runner's npm run check still selects only its 13 HTTP scenarios
[ ] Each port's build reads spec/conformance/features/ and fails on a scenario with no test
[ ] Release: the case list's version and the runner's package, and a changelog line under Changes
Phase S5 · A database-neutral schema
The spec stops shipping SQL. It defines the tables once, without naming a database product: each column has a kind (uuid, text, int64, autonumber, timestamp, epoch_ms, json), each kind has a rule for how its values are written, and the spec's existing behaviour rules stay as they are. Each adapter package (tarodomain-rust's sqlx and Cloudflare crates, tarodomain-go-postgres …) owns its migrations, its map from kinds to its database's types, and its repositories. Everything an adapter needs is in this repo, so it reaches every port through its spec/ submodule. The dialect files stay until every port has moved off them, so no port breaks when it moves its pin: no step here is a breaking change.
Step S5.1 · model.json
Files: schema/model.json (new)
[x] Every table, with its columns in order, each column's name, kind and nullability, and its default as a JSON value of its kind (0, 1, '', []), then the primary key, unique keys and indexes. The one partial index's condition is "position is null", not SQL; a database with no partial indexes indexes every row
[x] kinds: each kind's encoding rule. uuid is lower case with hyphens; a timestamp is UTC, at least millisecond precision, and ISO 8601 with milliseconds where it is stored as text; epoch_ms is milliseconds since the Unix epoch; json is the document §27.1 describes for that column; autonumber is assigned by the database, increases, and is never reused
[x] position_models: at-insert (one writer: events.position is the autonumber key, no counters table, as on D1) and sequenced (seq is the autonumber key, position starts unassigned and the Sequencer sets it, counters holds the event-position row, §24.4.1). Each table or column that belongs to only one model says which model
[x] revisions: 1 (the schema as of v1.0.0) and 2 (sagas.version, sagas.compensations, processed_commands.result and the event-position row, with how rows saved before it are filled in: version 1, compensations [], result null, the counter at the highest position or 0). A column added after revision 1 names its revision. Revision 3 comes with Step S5.2
[x] required_rows: the rows a database at a given revision must hold (counters' event-position under the sequenced model)
[x] Generated from columns.json: the same 10 tables and 66 columns in the same order, and the same keys and indexes. Table and column names are kept, so every adapter's queries name the same things
Step S5.2 · The revision record
Files: schema/model.json, schema/d1/0003_schema_revision.sql, schema/sqlite/0003_schema_revision.sql, schema/postgres/0003_schema_revision.sql, schema/columns.json
[x] New table tarodomain_schema_revision (revision int64 primary key, applied_at timestamp): one row per revision applied, inserted with the revision's change, whichever migration tool applied it. Any adapter can read which revision a database is at without knowing another adapter's migration tool. model.json gains the table, revision 3 and its required rows
[x] 0003 in each dialect directory creates it and inserts revisions 1, 2 and 3, so ports still copying the files stay in step with model.json
[x] python3 schema/check.py --write records 0003; the columns.json diff is the new table and the three hashes. --require postgres passes on D1, SQLite and PostgreSQL 16
Step S5.3 · check.py checks the model
Files: schema/check.py, .github/workflows/schema.yml
[x] model.json is checked against itself: every column has a known kind, defaults suit their kind, keys and indexes name existing columns, every table and column added after revision 1 is named by a revision, and every position-model mark names a defined model
[x] For as long as the dialect directories exist, each one is checked against model.json through a reference map from kind to type for D1, SQLite and PostgreSQL (D1 is at-insert, SQLite and PostgreSQL are sequenced). The map lives in check.py, not in the spec
[x] python3 schema/check.py --require postgres passes: the model is consistent, and D1, SQLite and PostgreSQL 16 each match columns.json and model.json. Eleven broken copies of the model (an unknown kind, a default of the wrong kind, a key or index naming a missing column, a where that isn't '<column> is null', a revision out of range or named by nothing, an unknown position model, a fill of a missing column, a nullable key column) each fail. The workflow needs no change
Step S5.4 · The adapter guide and §27
Files: schema/README.md, README.md (§22.2, §24.1–§24.4.1, §26.4, §27, Glossary), CHANGELOG.md
[x] schema/README.md becomes the guide for writing an adapter: read spec/schema/model.json with the standard library's JSON reader; choose a type for each kind that keeps its encoding rule; declare at-insert or sequenced; write migrations in the adapter package, one per revision, never changing a released one; record each revision in tarodomain_schema_revision; and write the adapter's schema test
[x] Joining a database: an adapter whose migrations didn't create the tables reads tarodomain_schema_revision and checks the tables against model.json through its own type map before it starts. A revision it doesn't know, or a type that differs from its own map, stops it with SCHEMA_MISMATCH (new, configuration, §22.2), naming the table and column. Two adapters can share one database when their type maps and position models match; otherwise each needs its own database
[x] §27 states the model in neutral terms and points at model.json; §27.2 becomes the kinds and their encoding rules. The D1, SQLite, PostgreSQL and Serverpod type tables move to schema/README.md as examples, not rules, with Serverpod's id column as Serverpod's own mapping
[x] §24.3, §24.4 and §26.4 say a provider applies its own adapter's migrations, not schema/<dialect>/
[x] The dialect directories, columns.json and the 0001–0003 files are marked deprecated, to be removed in Step S5.7
Step S5.5 · Schema cases
Files: cases/cases.json, cases/check.py, conformance/features/schema.feature
[x] schema.matches-columns-json becomes schema.matches-model: the adapter's migrations on an empty database give the tables of model.json, through its type map and position model
[x] New: schema.records-revision (each revision applied is recorded), schema.fills-older-rows (rows saved before revision 2 get version 1, compensations [], result null, the counter the highest position; snapshots survive revision 4), schema.refuses-unknown-revision and schema.refuses-mismatched-table (joining a database), and schema.kind-encodings (moved here from S6.5)
[x] Each case a scenario in schema.feature; python3 cases/check.py passes (133 cases), and the runner's npm run check still parses every feature and selects its 13 HTTP scenarios
[ ] Each port's plan gets a box: its adapter packages own their migrations and type map, and its schema test reads spec/schema/model.json
Step S5.6 · Release v2.2.0
Files: README.md, CHANGELOG.md, cases/cases.json, conformance/package.json
[x] Only after Phase S6, which this release carries too
[x] Version line, the case list's version and the runner's package to 2.2.0, and the changelog dated. A minor release: it adds model.json, the revision record, the Phase S6 rules and their cases, and keeps every file a port reads today
[x] make cek, the schema check and the case list pass (no Makefile here: python3 cases/check.py, 303 cases; npm run check in node:22; python3 schema/check.py --require postgres on PostgreSQL 16)
[x] Tag v2.2.0, pushed; ports move spec/ to it
Step S5.7 · The dialect files go
Files: schema/d1/, schema/sqlite/, schema/postgres/, schema/columns.json (deleted), schema/check.py, .github/workflows/schema.yml, schema/README.md
[ ] Only once every port's schema test reads model.json and its adapters ship their own migrations (the S5.5 box ticked in every port plan)
[ ] The three directories and columns.json go. check.py checks model.json alone, and the workflow loses its PostgreSQL service
[ ] Released with the next version; nothing a port reads is removed by then
Phase S6 · Full coverage
An audit of README.md against conformance/features/ (2026-12-04) found about 128 rules covered, 39 partly and 73 not at all, one scenario that contradicts the spec, and six places where the spec itself was unclear or wrong. The case list was complete in that every case had a scenario (S4.12), not in that every rule had a case. This phase settles the six, then adds or extends a case for every rule found missing or partial, each with its scenario.
Step S6.1 · Six spec gaps decided
Files: README.md (§8.2, §10.5, §13.1, §13.2, §14.1, §18.3, §21.2, §21.3, §24.4.3, §27.1, §27.4, §29.1), CHANGELOG.md, schema/model.json, schema/check.py, schema/columns.json, schema/README.md, schema/{d1,sqlite,postgres}/0004_snapshot_key.sql
[x] Delivery retries: one loop per failure, the deliverer's. §21.2's in-process retry fought §10.5's queue retry. DeadLetterWriter.onFailure(handlerName, event, error, deliveries) → retry | dead-lettered: non-retryable or retryable at maxDeliveries (default 5) is dead-lettered, SAGA_EVENT_EARLY always retries (its window decides). The queue consumer retries with retryDelaySeconds (default 30) and never leaves a message unacked and unretried; the wake-up worker leaves or deletes; catch-up counts in subscriptions.failed_event_id and failed_attempts (columns the schema had and the spec never used), so a failing event no longer blocks a subscription forever, and a non-retryable one is dead-lettered, not skipped unrecorded
[x] §13.1: "fresh" is no saga stored, not currentStep == null, so a just-started saga ignores an event it has no handler for instead of throwing SagaNotStartedError
[x] §13.2: COMPENSATING + startsWhen → SagaAlreadyStartedError
[x] §8.2: source_type joins the snapshots key, (source_uuid, source_type, source_version), schema revision 4. model.json gains key_revision; 0004 rebuilds the table on D1 and SQLite and alters it on PostgreSQL. check.py --require postgres passes, and a snapshot written at revision 3 survives 0004 on all three
[x] §29.1: build() throws one error listing every issue with its own code; the error's code is theirs when they share one, else INVALID_CONFIGURATION
[x] §14.1: in strong mode the mark is a plain insert too; losing the race on its key rolls the whole unit back and answers duplicate with the first run's result, not retried
Step S6.2 · Cases for S6.1, and the wrong scenario
Files: cases/cases.json, conformance/features/*.feature (new: validation)
[x] queue-consumer.retry-or-dead-letter: the retryable row calls message.retry with a delay (it said "not acked", which loses the message on Cloudflare Queues); a succeeds row; a row at maxDeliveries
[x] dead-letters.on-failure (outline over the four rules), catch-up.failure-counted (stop, count, dead-letter at maxDeliveries and advance, clear on success), wake-up-bus.worker-loads-by-id gains non-retryable and maxDeliveries rows. catch-up.non-retryable-skips becomes catch-up.non-retryable-dead-lettered, and catch-up.retryable-stops records the failure on the cursor
[x] saga.unhandled-event-ignored (a just-started saga with currentStep null, a later one, a COMPENSATING one, and no saga stored), saga.state-machine gains COMPENSATING + startsWhen
[x] snapshot-store.type-in-key, validation.all-issues-one-error (new validation.feature). The strong race extends pipeline.mark-race-is-duplicate into an outline over both pipelines instead of a new case. python3 cases/check.py passes (138 cases), and npm run check parses every feature
Step S6.3 · Cases: §1–§10
Files: cases/cases.json, conformance/features/*.feature (new: value-object, aggregate-id, aggregate)
[x] Envelope defaults, names and versions, freezing, serialization and rehydrate, command names and SerializedCommand; ExecutionContext ID validation; the upper-case eventId and late-step name inputs of the ID vectors
[x] Value objects (frozen, equality, INCOMPARABLE_VALUE, validate errors, with) and AggregateId (factories, lower case)
[x] AggregateRoot: version and uncommitted events, loadFromHistory, a throwing handler changes nothing, unknown events, the snapshot round trip
[x] Event store: stream ID convention, maxCount, reading from the start, stream queries, deleteStream, upcaster chain, registry knows
[x] Repository: loadOrNull, load from a snapshot, not found, save with no changes, snapshotEvery, StateRepository.save; command bus: unregistered command, dispatchAll, canDispatch
[x] Snapshot store list and deleteAll, the second save wins; saga store loadByCorrelationId, completedAt and failureReason, delete and count, startedAt kept across save, complete and fail (P8 and P14 depend on it)
[x] InMemoryEventBus fail-fast, subscribe by name, publishAllWithResults; the Cloudflare queue bus chunks at 100
Step S6.4 · Cases: §11–§18
Files: cases/cases.json, conformance/features/*.feature (new: projection)
[x] Pipelines: eventual handlers outside the unit of work, per-command consistency override, a strong saga-save conflict reruns the outer command, a nested eventual command joins, a lost enqueue caught up, context cleared, retries exhausted rethrow, computeDelay cap and jitter, UnitOfWork.execute
[x] Projections: handle marks once and skips repeats, unknown events marked, shard instances; processed_events deleteOld, count by handler, another instance is another mark
[x] Sagas: handler priority (saga.unhandled-event-ignored is done in S6.2), dispatch failure saves nothing, early-event boundaries (n = c + 1, n ≤ c, no step), conflict retries exhausted, a pop-save conflict in timeout compensation not retried
[x] Idempotency: expired command runs again, getProcessedAt, count, list; state repository publishes events
[x] Catch-up: SubscriptionManager (ensure, reset, isCaughtUp false, areAllCaughtUp, lag report), hasMore, backpressure budgets, a stream subscription read with loadStreamAfterEvent
Step S6.5 · Cases: §19–§29
Files: cases/cases.json, conformance/features/*.feature (new: rebuild, di, builder, container, trace, validation)
[x] Timeouts: loadTimedOut maxCount, no handler keeps the stack, the give-up dead letter's fields
[x] Rebuild flow and options; dead letters count, deleteOld, 30-day retention, a replayed marked event is a repeat; RetryPolicy defaults
[x] Errors: every code in its category, the 4xx-only context, log level
[x] DI: missing dependency, lifetimes, cycles. Builder: consistency and snapshotEvery overrides. Validation: startup errors, DispatchGuard
[x] Leases: renew held, a worker runs a job only under its lease, overlapping CronDispatcher runs; wake-up bus sends nothing on rollback
[x] HTTP and containers: x-request-id sets correlationId and must be a UUID, a fresh UUIDv7 command ID, health's role, role selection, migrate exit codes, PORT default, worker serves only /health
[x] current_step '' loads as null; the causation tree
[x] python3 cases/check.py passes: 236 cases, each with a scenario (S6.3 47 new and 5 extended, S6.4 26 new, S6.5 25 new and 4 extended), and npm run check parses every feature. Written by three agents in parallel worktrees, each owning its own feature files, then merged
[x] Spec gaps the case writers found, left out or narrowed rather than guessed, decided in Step S6.6: dead-letter retention (what runs the cleanup), CorrelationTrace (its types, and events.command_causation_id), rebuild's continueOnError, ExecutionContext after a failed dispatch, ensureAllSubscriptions' return, dispatchAll without continueOnError and BatchDispatchResult, a duplicate subscribe, whether raise rethrows, knows with an upcast version, which of TARODOMAIN_ROLE and the argument wins, the worker's answer off /health, maxPassesPerSubscription's default, hasMore at exactly batchSize, who enqueues a nested eventual command's events, the per-issue codes and warnings of §29.1–§29.2
Step S6.6 · Fifteen more gaps decided
Files: README.md (§2.1, §2.4, §3.2, §3.4, §4.2, §5.2, §5.5, §9.2, §10.4, §11.1, §11.5, §12.1, §14.1, §14.2, §18.2–§18.4, §19.1, §20.1, §21.1, §21.2, §24.4.2, §26.1, §26.4, §28.3, §29.1, §29.2), CHANGELOG.md, cases/cases.json, conformance/features/*.feature (new: trace)
[x] Spec: commandCausationId and the CorrelationTrace types and tree; the cleanup job and its lease; the rebuild's options, RebuildResult and continueOnError; dispatchAll and BatchDispatchResult; each startup issue's code, the one warning, and DispatchGuard's codes and modes; and the small ones (fromUuidv7, getStreamVersion 0, knows with a version, raise rethrows, context cleared on failure, startedAt fixed, duplicate subscribe ignored, nested eventual enqueue, computeDelay order, shards, ensureAllSubscriptions, batchSize 100 and hasMore, maxPassesPerSubscription 10, loadTimedOut order, replayed repeat deleted, renew and release SQL, role precedence, worker 404)
[x] Cases: each decision extends its case or adds one (envelope.command-causation-id, trace.causation-tree, dead-letters.cleanup-job, rebuild.continue-on-error, rebuild.max-passes, validation.unused-event-warning; about 20 extended). The case writer's seven remarks on the new text (commandCausationId's validation, completed and maxPasses, the worker row, duplicate event types, the retention option, eventsProcessed) tightened the spec before commit. python3 cases/check.py passes (242 cases), and npm run check parses every feature
[x] A second audit (2026-12-04) found about 348 rules covered, 29 partly and 20 not at all, five scenarios that contradict the spec, and some twenty places where the spec was wrong or silent. Steps S6.7 and S6.8 take them
Step S6.7 · The second audit's spec problems decided
Files: README.md (§2.2, §3.1, §3.2, §3.4, §5.1, §5.5, §8.1, §9.1, §9.2, §10.5, §11.1, §11.2, §11.4, §11.5, §13.1, §13.3, §14.1, §16.2, §18.1–§18.4, §19.1–§19.3, §20.1, §20.2, §21.1, §21.3, §22.2, §22.3, §23.2, §26.1, §27.4, §28.2), CHANGELOG.md, schema/README.md, cases/cases.json, conformance/features/{event-store,sequencer,saga-handler}.feature
[x] The five contradictions: loadStream's fromVersion is exclusive, as every from or after argument is; a Sequencer gives positions in insert order to events committed before one run; an ignored event writes nothing, and with no saga stored it is skipped; the early check applies to a RUNNING saga only, so the P19 replay is a late step; §28.2's IDs stand for UUIDs
[x] The bugs: with no saga stored only startsWhen is looked for; loadTimedOut and loadByStatus take a sagaType; an event for an ended saga is acked and logged, not dead-lettered; the pipelines use ExecutionContext.run; cursors read by last_position; isCaughtUp reads the subscription's own stream; a database with no schema_revision is at revision 2 or 1; the HTTP request, its status and POST /migrate
[x] The silences: currentStep and failureReason, AppendResult, LagReport, the backpressure report, list options and orders, rebuildAll, rebuildShards, rebuildType and their results, SagaTimeout.lastStep, request lifetime from the root, a duplicate with no stored result, complete and fail across statuses, a rejected saga mark in a strong unit, a failed enqueue's answer, maxMs, EVENT_VERSION_MISMATCH, snapshotVersion, command freezing, unknown IDs, an undeserializable message's dead letter, INTERNAL_ERROR
[x] The four contradicting scenarios fixed, with their cases' summaries; python3 cases/check.py passes (242 cases), and npm run check parses every feature
Step S6.8 · Cases for the second audit
Files: cases/cases.json, conformance/features/*.feature
[x] A case, or a row of one, for each rule the audit found missing or partial, and for each S6.7 decision: 59 new cases and about 30 extended, written by three agents in parallel worktrees, each owning its own feature files and recording its case-list changes in a file of its own, so the merge had no conflict. pipeline.context-cleared becomes pipeline.context-restored (unreleased, so renamed)
[x] The case writers' remarks, where the spec was silent, decided in the spec before commit: command envelope defaults, EventRef.version, exists, save clears the context, updatedAt, loadTimedOut without offset, a body with no event_type, a timeout on an empty stack, eventsPerSecond, RetryPolicy's cap then jitter, shard order, disableValidation
[x] python3 cases/check.py passes (301 cases), and npm run check parses every feature
[x] A third audit, of what S6.7 and S6.8 changed (2026-12-04), found 4 rules uncovered, 5 partly covered, 2 stale scenarios (the P11 replay and overlapping Sequencers) and 5 spec problems (advance and lastPosition, stoppedBy ties, fail's reason, "commit order" in §24.4.1, the HTTP 404 against its category). All fixed: 2 new cases and 9 extended, python3 cases/check.py passes (303 cases), and npm run check parses every feature
