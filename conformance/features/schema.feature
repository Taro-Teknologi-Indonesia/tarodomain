Feature: Database schema
  schema/model.json defines the tables once, for every database (§27). Each
  column has a kind (§27.2), each store a position model (§27.3), and the
  tables change by numbered revisions, recorded in tarodomain_schema_revision
  (§27.4). An adapter picks a type of its database for each kind and writes
  its own migrations; these scenarios hold for every adapter a port has, each
  through its own map from kind to type.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @schema.matches-model
  Scenario: The adapter's migrations give the tables of model.json
    Given an empty database of the adapter's kind
    When the adapter's migrations are applied to it
    Then its tables are the tables of schema/model.json under the adapter's position model
    And each has the columns in order, with the type the adapter maps each kind to
    And the nullability, defaults, primary key, unique keys and indexes model.json lists

  @schema.records-revision
  Scenario: Each revision applied is recorded
    Given an empty database of the adapter's kind
    When the adapter's migrations are applied to it
    Then tarodomain_schema_revision has a row for each revision in model.json
    And the database's revision is the highest of them

  @schema.revision-row-atomic
  Scenario: A revision's row is written in the same transaction as its change
    Given a database at revision 3
    And revision 4's migration fails after its change to tarodomain_snapshots
    When the adapter applies revision 4
    Then the migration's transaction rolls back
    And tarodomain_snapshots has its revision 3 primary key
    And tarodomain_schema_revision has no row for revision 4, so the database's revision is still 3

  @schema.fills-older-rows
  Scenario: Rows written before a revision are filled in as it says
    Given a database at revision 1 with a saga, a command mark and an event at position 7
    And a snapshot written at revision 3
    When the adapter applies the later revisions
    Then the saga has version 1 and compensations []
    And the command mark's result is null
    And under the sequenced model the event-position counter is 7
    And the snapshot is still there

  @schema.join-applies-missing
  Scenario Outline: Joining a database that matches the model at its revision applies the missing revisions
    Given a database made by another tool, whose tables match model.json at revision <revision> through the adapter's map
    And <revision rows>
    And the adapter's migrations reach revision 4
    When the adapter starts on it
    Then it takes the database to be at revision <revision>
    And it starts, and applies revisions <applied>, in order
    And tarodomain_schema_revision then has a row for each of revisions 1, 2, 3 and 4

    Examples:
      | revision | revision rows                                                                          | applied                                                              |
      | 3        | its tarodomain_schema_revision has rows for revisions 1, 2 and 3                       | 4                                                                    |
      | 2        | it has no tarodomain_schema_revision table, and tarodomain_sagas has a version column  | 3 and 4, revision 3's migration inserting the rows for 1, 2 and 3    |
      | 1        | it has no tarodomain_schema_revision table, and tarodomain_sagas has no version column | 2, 3 and 4, revision 3's migration inserting the rows for 1, 2 and 3 |

  @schema.autonumber-not-reused
  Scenario Outline: An autonumber is never given again, even after a rollback
    Given a row inserted into <table> in a transaction, which gave it <column> k
    And that transaction <ended>
    When another row is inserted into <table> and committed
    Then its <column> is greater than k

    Examples:
      | table                   | column                                        | ended                                   |
      | tarodomain_events       | position under at-insert, seq under sequenced | rolled back                             |
      | tarodomain_dead_letters | id                                            | rolled back                             |
      | tarodomain_events       | position under at-insert, seq under sequenced | committed, and the row was then deleted |

  @schema.refuses-unknown-revision
  Scenario: A database at a newer revision is refused
    Given a database whose tarodomain_schema_revision holds a revision the adapter doesn't know
    When the adapter starts on it
    Then it stops with SCHEMA_MISMATCH
    And it writes nothing to the database

  @schema.refuses-mismatched-table
  Scenario Outline: A database whose tables differ is refused
    Given a database at the adapter's revision, made by another tool
    And in it <difference>
    When the adapter starts on it
    Then it stops with SCHEMA_MISMATCH naming <table> and <column>

    Examples:
      | difference                                                                | table              | column        |
      | tarodomain_sagas has no compensations column                              | tarodomain_sagas   | compensations |
      | tarodomain_events.event_id has another type than the adapter maps uuid to | tarodomain_events  | event_id      |
      | tarodomain_locks.holder is nullable                                       | tarodomain_locks   | holder        |
      | tarodomain_streams has an extra column note                               | tarodomain_streams | note          |

  @schema.kind-encodings
  Scenario Outline: Stored values keep their kind's rule
    Given an adapter that stores <kind> as text
    When it writes <value>
    Then the stored text is <stored>

    Examples:
      | kind      | value                                | stored                               |
      | uuid      | 0190A5B2-7C3E-7000-8000-000000000001 | 0190a5b2-7c3e-7000-8000-000000000001 |
      | timestamp | 2026-12-04 09:30:00 UTC              | 2026-12-04T09:30:00.000Z             |
      | timestamp | 2026-12-04 09:30:00.5 at UTC+7       | 2026-12-04T02:30:00.500Z             |
