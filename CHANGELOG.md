# Changelog

Changes to the TaroDomain specification. Each entry names the README sections it changes and, in brackets, the problem it fixes from the plan's Problems to fix table (P1, P2 …).

## Unreleased (v1.1.0)

- §9.1, §9.2, §13.3: the saga save is versioned. `save` takes `expectedVersion` (0 for a new saga), and a different stored version throws a retryable `OPTIMISTIC_CONCURRENCY` with `sagaType`, `sagaId` and both versions; `complete` and `fail` bump the version. `SagaRecord` gains `version`. On a conflict the saga handler reloads the saga and handles the event again; derived command IDs make the resent commands duplicates. Replaces the last-writer-wins upsert, which lost a concurrent transition (P1)
- §2.2, §13.1: a command a saga creates gets a UUIDv7 derived from `"<sagaType>/<eventId>"`, its index and the event's `occurredAt`, so handling an event again makes the same IDs and the resent commands are duplicates. A saga handler must be deterministic for a given event and state. Replaces a fresh UUIDv7 per dispatch, which ran a saga step twice after a crash or a save conflict (P2)
- §11.2, §11.4, §14.1, §15.2, §24.1: in eventual mode the command's events and its `processed_commands` mark are one atomic write (a transaction, or one D1 batch), and the bus publishes the events only after it commits. The mark is a plain insert in that write, so a run that loses the race on its key writes nothing and treats the command as a repeat. A provider offers a unit of work in both modes; eventual mode uses it for the append and the mark only. Replaces a separate append and mark, where a crash between them let the client's retry apply the command twice (P3)
