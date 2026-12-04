Feature: AggregateId
  An AggregateId (§2.4) is a ValueObject<string> holding a UUID. generate
  makes a new UUIDv7, fromExisting takes a UUID of any version, and
  fromUuidv7 only a UUIDv7. The value is stored in lower case.

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @aggregate-id.factories
  Scenario Outline: Each factory takes the UUIDs it should and rejects the rest
    When AggregateId.<call> is called
    Then <result>

    Examples:
      | call                                                 | result                                              |
      | generate()                                           | its value is a new UUIDv7                           |
      | fromExisting("0b6e3c1a-2f4d-4a8b-9c3e-5d7f1a2b3c4d") | its value is "0b6e3c1a-2f4d-4a8b-9c3e-5d7f1a2b3c4d" |
      | fromExisting("0190a5b2-7c3e-7000-8000-0000000000aa") | its value is "0190a5b2-7c3e-7000-8000-0000000000aa" |
      | fromExisting("not-a-uuid")                           | it throws VALUE_OBJECT_INVALID                      |
      | fromUuidv7("0190a5b2-7c3e-7000-8000-0000000000aa")   | its value is "0190a5b2-7c3e-7000-8000-0000000000aa" |
      | fromUuidv7("0b6e3c1a-2f4d-4a8b-9c3e-5d7f1a2b3c4d")   | it throws VALUE_OBJECT_INVALID                      |
      | fromUuidv7("not-a-uuid")                             | it throws VALUE_OBJECT_INVALID                      |

  @aggregate-id.lower-case
  Scenario: An AggregateId is stored in lower case, so equality ignores case
    When AggregateId.fromExisting is called with "0190A5B2-7C3E-7000-8000-0000000000AA"
    Then its value is "0190a5b2-7c3e-7000-8000-0000000000aa"
    And it equals AggregateId.fromExisting("0190a5b2-7c3e-7000-8000-0000000000aa")
    And the two hashCodes are equal
