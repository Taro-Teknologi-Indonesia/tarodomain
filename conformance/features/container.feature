Feature: Containers
  One image runs every part of an application (§26.4). Its role, api,
  worker or migrate, comes from the TARODOMAIN_ROLE environment variable or
  the first argument. The api and worker roles listen on PORT; migrate
  applies the database's missing revisions (§27.4) and exits.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @container.role-selection
  Scenario Outline: The role comes from TARODOMAIN_ROLE or the first argument
    Given the image is started <how>
    When it starts
    Then it runs the <role> role

    Examples:
      | how                                                        | role    |
      | with TARODOMAIN_ROLE "worker" and no argument              | worker  |
      | without TARODOMAIN_ROLE, with the first argument "api"     | api     |
      | without TARODOMAIN_ROLE, with the first argument "migrate" | migrate |

  @container.migrate-exit-code
  Scenario Outline: migrate exits 0 when done, non-zero on failure
    Given a database <state>
    When the image runs the migrate role
    Then provider.initialize() is run
    And the process exits with <exit code>

    Examples:
      | state                                                 | exit code                                                                 |
      | that lacks revisions the adapter's migrations have    | 0, once every missing revision is applied and recorded in schema_revision |
      | that has every revision the adapter's migrations have | 0                                                                         |
      | that refuses a migration                              | a non-zero code                                                           |

  @container.port-default
  Scenario Outline: The api and worker roles listen on PORT, 8080 by default
    Given a database that answers
    And the image runs the <role> role <port setting>
    When GET /health is requested on port <port>
    Then the answer is 200 with status "ok"

    Examples:
      | role   | port setting     | port |
      | api    | without PORT     | 8080 |
      | api    | with PORT "9090" | 9090 |
      | worker | without PORT     | 8080 |

  @container.worker-health-only
  Scenario: The worker serves only GET /health
    Given a database that answers
    And the image runs the worker role
    When GET /health is requested
    Then the answer is 200 with { "status": "ok", "role": "worker" }
    But a command POSTed to it is not dispatched
