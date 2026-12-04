Feature: Snapshot store
  The SnapshotStoreAdapter (§8.1) keeps snapshots of an aggregate by
  sourceUuid, sourceType and version. save is an idempotent upsert; the
  store loads the latest snapshot or one at a version, and deletes the ones
  below a version, or all of them.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @snapshot-store.save-upserts
  Scenario: Saving a snapshot twice for one version keeps one row, with the second save's data
    Given a snapshot saved for a sourceUuid at sourceVersion 5 with data { balance: 100 }
    When a snapshot for the same sourceUuid, sourceType and sourceVersion is saved with data { balance: 200 }
    Then count returns 1
    And loadAtVersion with version 5 returns the snapshot with data { balance: 200 }

  @snapshot-store.type-in-key
  Scenario: Two aggregate types that share a UUID keep separate snapshots
    Given a snapshot of type "Account" for sourceUuid U at sourceVersion 5
    When a snapshot of type "Profile" for sourceUuid U at sourceVersion 5 is saved
    Then loadLatest for U and "Account" returns the Account snapshot
    And loadLatest for U and "Profile" returns the Profile snapshot
    And count for U and "Account" returns 1
    And deleteBefore for U, "Profile" and version 6 leaves the Account snapshot

  @snapshot-store.load-latest-and-at-version
  Scenario: loadLatest returns the highest version and loadAtVersion the one asked for
    Given snapshots for a sourceUuid at versions 5 and 10
    Then loadLatest returns the snapshot at version 10
    And loadAtVersion with version 5 returns the snapshot at version 5
    And loadAtVersion with version 7 returns null

  @snapshot-store.delete-before
  Scenario: deleteBefore removes the lower versions and returns how many
    Given snapshots for a sourceUuid at versions 5, 10 and 15
    When deleteBefore is called with version 15
    Then it returns 2
    And only the snapshot at version 15 is left

  @snapshot-store.list-and-delete-all
  Scenario: list returns an aggregate's snapshots, and deleteAll removes them
    Given snapshots for sourceUuid U and sourceType "Account" at versions 5 and 10
    And a snapshot for another sourceUuid V and sourceType "Account" at version 5
    Then list for U and "Account" returns the snapshots at versions 10 and 5, newest first
    When deleteAll is called for U and "Account"
    Then list for U and "Account" returns no snapshots
    And count for U and "Account" returns 0
    And loadLatest for U and "Account" returns null
    And V's snapshot is still there

  @snapshot-store.list-paging
  Scenario Outline: list skips offset snapshots and returns at most maxCount, newest first
    Given snapshots for sourceUuid U and sourceType "Account" at versions 1 to 120
    When list is called for U and "Account" with <options>
    Then it returns <snapshots>

    Examples:
      | options                     | snapshots                                                          |
      | no options                  | 100 snapshots, versions 120 down to 21: maxCount is 100 by default |
      | { maxCount: 10 }            | versions 120 down to 111                                           |
      | { maxCount: 10, offset: 5 } | versions 115 down to 106                                           |
      | { offset: 110 }             | versions 10 down to 1                                              |
