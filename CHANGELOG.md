# Changelog

Changes to the TaroDomain specification. Each entry names the README sections it changes and, in brackets, the problem it fixes from the plan's Problems to fix table (P1, P2 …).

## Unreleased (v1.1.0)

- §9.1, §9.2, §13.3: the saga save is versioned. `save` takes `expectedVersion` (0 for a new saga), and a different stored version throws a retryable `OPTIMISTIC_CONCURRENCY` with `sagaType`, `sagaId` and both versions; `complete` and `fail` bump the version. `SagaRecord` gains `version`. On a conflict the saga handler reloads the saga and handles the event again; derived command IDs make the resent commands duplicates. Replaces the last-writer-wins upsert, which lost a concurrent transition (P1)
