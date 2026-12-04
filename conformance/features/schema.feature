Feature: Database schema
  The tables are defined by the SQL files in schema/, applied in number
  order (§27). schema/columns.json lists every table's columns, keys and
  indexes after the last file (§27.1), with each column's type per SQL
  dialect (§27.2). A port's migrations must give exactly those tables, in
  every dialect the port supports.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @schema.matches-columns-json
  Scenario: The port's migrations give the tables of columns.json
    Given an empty database of a dialect the port supports
    When the port's migrations are applied to it
    Then its tables are the tables of schema/columns.json for that dialect
    And each has the columns, types, primary key, other keys and indexes listed there
