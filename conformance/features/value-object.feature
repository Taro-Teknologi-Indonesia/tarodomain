Feature: Value object
  A ValueObject<T> (§2.3) is defined by its value, not by identity. Its
  value is deeply frozen, equality is structural, and its validate hook
  checks the value whenever an instance is made, by the constructor or by
  with(mutator).

  Each scenario is one case of cases/cases.json, named by its tag; a port's
  test names the case ID. The runner skips them: none is tagged strong
  or eventual.

  @value-object.value-deeply-frozen
  Scenario: A value object's value is deeply frozen
    Given a value object whose value is { amount: 100, currency: { code: "IDR" } }
    When its value's amount is changed, or its currency's code
    Then each change fails
    And the value is still { amount: 100, currency: { code: "IDR" } }

  @value-object.structural-equality
  Scenario Outline: equals compares the class and the value deeply, and hashCode agrees with it
    Given a <left>
    And a <right>
    Then the first's equals with the second returns <equals>
    And when equals returns true, the two hashCodes are equal

    Examples:
      | left                                              | right                                                             | equals |
      | Money with value { amount: 100, currency: "IDR" } | separate Money with value { amount: 100, currency: "IDR" }        | true   |
      | Money with value { amount: 100, currency: "IDR" } | Money with value { amount: 200, currency: "IDR" }                 | false  |
      | Money with value { amount: 100, currency: "IDR" } | Price, another class, with value { amount: 100, currency: "IDR" } | false  |

  @value-object.unordered-incomparable
  Scenario: compareTo on a value object without an order throws INCOMPARABLE_VALUE
    Given a value object class that defines no order
    When compareTo is called on one of its instances with another
    Then it throws INCOMPARABLE_VALUE

  @value-object.validate-rejects
  Scenario Outline: validate rejects a value, and only a framework error passes through as it is
    Given a value object class whose validate <validate>
    When an instance is made with a value
    Then <result>

    Examples:
      | validate                                       | result                                          |
      | returns true                                   | the instance is made                            |
      | returns false                                  | it throws VALUE_OBJECT_INVALID                  |
      | throws a DomainError with code NEGATIVE_AMOUNT | it throws that error, with code NEGATIVE_AMOUNT |
      | throws an error that isn't a framework error   | it throws VALUE_OBJECT_CONSTRUCTION_FAILED      |

  @value-object.with-validates
  Scenario: with(mutator) returns a new instance, validated
    Given a Money value object with value { amount: 100 }, whose validate returns false for a negative amount
    When with is called with a mutator that sets amount to 200
    Then it returns a new Money with value { amount: 200 }
    And the first Money's value is still { amount: 100 }
    When with is called with a mutator that sets amount to -1
    Then it throws VALUE_OBJECT_INVALID
