import Foundation
import XCTest
@testable import NullPlayer

/// The binding `Expression` language, without a corpus.
extension AIMPSkinExpression {
    static func evaluate(_ text: String, value: Double) -> Double? { AIMPSkinExpression(text)?.evaluate(value: value) }

    static func evaluate(_ text: String, variables: [String: Double]) -> Double? {
        AIMPSkinExpression(text)?.evaluate(variables: variables)
    }
}

final class AIMPSkinExpressionTests: XCTestCase {
    // MARK: - Expressions

    func testExpressionsTheCorpusUses() {
        XCTAssertEqual(AIMPSkinExpression.evaluate("not value", value: 0), 1)
        XCTAssertEqual(AIMPSkinExpression.evaluate("not value", value: 3), 0)
        XCTAssertEqual(AIMPSkinExpression.evaluate("value=1", value: 1), 1)
        XCTAssertEqual(AIMPSkinExpression.evaluate("value<>50", value: 50), 0)
        XCTAssertEqual(AIMPSkinExpression.evaluate("value div 3600", value: 7300), 2)
        XCTAssertEqual(AIMPSkinExpression.evaluate("(value+1) mod 3", value: 4), 2)
        XCTAssertEqual(AIMPSkinExpression.evaluate("if(value3,value1,value2)",
                                                   variables: ["value1": 7, "value2": 9, "value3": 1]), 7)
        XCTAssertEqual(AIMPSkinExpression.evaluate("if(value3,value1,value2)",
                                                   variables: ["value1": 7, "value2": 9, "value3": 0]), 9)
        XCTAssertEqual(AIMPSkinExpression.evaluate("round(value)", value: 2.4), 2)
        XCTAssertEqual(AIMPSkinExpression.evaluate("log10(value)", value: 100), 2)
    }

    func testPrecedenceAndCase() {
        XCTAssertEqual(AIMPSkinExpression.evaluate("1+2*3", value: 0), 7)
        XCTAssertEqual(AIMPSkinExpression.evaluate("-value+1", value: 4), -3)
        XCTAssertEqual(AIMPSkinExpression.evaluate("1 or 0 and 0", value: 0), 1, "and binds tighter than or")
        XCTAssertEqual(AIMPSkinExpression.evaluate("NOT Value", value: 0), 1, "keywords and names ignore case")
        XCTAssertEqual(AIMPSkinExpression.evaluate("(0-5) mod 3", value: 0), -2, "mod truncates, as Pascal's")
        XCTAssertEqual(AIMPSkinExpression.evaluate("true and not false", value: 0), 1)
    }

    /// `not` binds below the comparisons and arithmetic and above `and` and `or`, as AIMP 5.40 reads
    /// a binding (#894: Antares' play key, `NOT Value = 1`, shows while paused, state 2). Each case
    /// was drawn by AIMP 5.40 on a key bound to the player state, playing (1) and paused (2).
    func testNotBindsBelowComparisonsAndAboveAnd() {
        let drawn: [(String, Double, Double)] = [
            ("NOT Value = 1", 0, 1),
            ("NOT Value", 0, 0),
            ("NOT Value - 1", 1, 0),
            ("NOT Value DIV 8 MOD 2", 1, 1),
            ("NOT Value AND 0", 0, 0),
            ("NOT Value OR 1", 1, 1),
            ("NOT Value = 2 OR Value = 2", 1, 1),
        ]
        for (text, playing, paused) in drawn {
            XCTAssertEqual(AIMPSkinExpression.evaluate(text, value: 1), playing, "\(text) playing")
            XCTAssertEqual(AIMPSkinExpression.evaluate(text, value: 2), paused, "\(text) paused")
        }
        XCTAssertEqual(AIMPSkinExpression.evaluate("not value1 and value2=1", variables: ["value1": 0, "value2": 1]),
                       1, "(not value1) and (value2 = 1)")
        XCTAssertEqual(AIMPSkinExpression.evaluate("not not value = 1", value: 1), 1)
        XCTAssertEqual(AIMPSkinExpression.evaluate("If( NOT Value=2,2,0)", value: 3), 2, "an argument reads it so too")
        // Bracketed, as the corpus writes a `not` inside arithmetic, it binds to its brackets only.
        XCTAssertEqual(AIMPSkinExpression.evaluate("(not value) = 1", value: 2), 0)
        XCTAssertEqual(AIMPSkinExpression.evaluate("2 * (not value) + 1", value: 0), 3)
    }

    /// Comparisons chain left to right, each 0 or 1 against the next: Luminescence's
    /// `Value1 = Value2 =Value3` shows its playlist's backing (#1383).
    func testComparisonsChainLeftToRight() {
        XCTAssertEqual(AIMPSkinExpression.evaluate("value = 2 = 1", value: 2), 1)
        XCTAssertEqual(AIMPSkinExpression.evaluate("value = 2 = 1", value: 3), 0)
        XCTAssertEqual(AIMPSkinExpression.evaluate("value = 2 =0", value: 3), 1)
        XCTAssertNil(AIMPSkinExpression("value = 2 ="))
    }

    /// A `not` right after an operator binds to its operand alone. Not measured in AIMP: no corpus
    /// skin writes one unbracketed; this pins the parser's fallback, not AIMP's rule.
    func testNotAfterAnOperatorBindsToItsOperand() {
        XCTAssertEqual(AIMPSkinExpression.evaluate("value * not value", value: 0), 0, "value * (not value), unmeasured")
        XCTAssertEqual(AIMPSkinExpression.evaluate("2 * not value", value: 0), 2, "2 * (not value), unmeasured")
    }

    /// A `not` after its operand negates it, as AIMP 5.40 reads Lux & Nox's `Value NOT ` (#1118):
    /// the corpus's only postfix form, trailing space and all. It binds as the leading `not` does,
    /// below the comparisons and above `and` (unmeasured past the bare form); a second postfix
    /// `not`, or an operand right after it, still does not compile.
    func testNotAfterItsOperandNegatesIt() {
        XCTAssertEqual(AIMPSkinExpression.evaluate("Value NOT ", value: 0), 1)
        XCTAssertEqual(AIMPSkinExpression.evaluate("Value NOT ", value: 1), 0)
        XCTAssertEqual(AIMPSkinExpression.evaluate("value not", value: 3), 0, "logical, any case")
        XCTAssertEqual(AIMPSkinExpression.evaluate("value = 1 not", value: 1), 0, "not (value = 1), unmeasured")
        XCTAssertEqual(AIMPSkinExpression.evaluate("value not and 1", value: 0), 1, "(not value) and 1, unmeasured")
        XCTAssertEqual(AIMPSkinExpression.evaluate("If(Value NOT,2,3)", value: 0), 2, "an argument reads it so too")
        XCTAssertEqual(AIMPSkinExpression.evaluate("not value not", value: 3), 1, "not (not value), unmeasured")
        XCTAssertNil(AIMPSkinExpression("value not not"))
        XCTAssertNil(AIMPSkinExpression("value not 1"))
        var names = AIMPSkinIndex.Names()
        names.compile("Value NOT ")
        XCTAssertFalse(names.rejectedExpressions.contains("Value NOT "), "a skin's own compiles as it loads")
    }

    /// Nesting is held to `nestingLimit`, counting the operand's own level: a chain of `not`s or of
    /// brackets one short of it compiles, the limit does not. A bracket costs one level, a `not`
    /// one, whichever rule reads it.
    func testTheNestingLimitIsExact() {
        let limit = AIMPSkinExpression.nestingLimit
        func nots(_ count: Int) -> String { Array(repeating: "not", count: count).joined(separator: " ") + " value" }
        XCTAssertNotNil(AIMPSkinExpression(nots(limit - 1)), "\(limit - 1) nots and the operand")
        XCTAssertNil(AIMPSkinExpression(nots(limit)), "one past")
        func brackets(_ count: Int) -> String {
            String(repeating: "(", count: count) + "value" + String(repeating: ")", count: count)
        }
        XCTAssertNotNil(AIMPSkinExpression(brackets(limit - 1)), "\(limit - 1) brackets and the operand")
        XCTAssertNil(AIMPSkinExpression(brackets(limit)), "one past")
    }

    /// Anything the evaluator cannot answer is nil, so the caller keeps the unshaped value.
    func testWhatEvaluatesToNil() {
        XCTAssertNil(AIMPSkinExpression("value +"), "incomplete syntax does not compile")
        XCTAssertNil(AIMPSkinExpression("(value"))
        XCTAssertNil(AIMPSkinExpression.evaluate("value / 0", value: 1))
        XCTAssertNil(AIMPSkinExpression.evaluate("value div 0", value: 1))
        XCTAssertNil(AIMPSkinExpression.evaluate("value2 + 1", value: 1), "an unknown variable")
        XCTAssertNil(AIMPSkinExpression.evaluate("min(1)", value: 0), "a call with the wrong arguments")
    }

    /// An operator where an operand is required is no unbound name, so it does not read as 0 even when unbound reads zero.
    func testAnOperatorWhereAnOperandIsRequiredDoesNotReadZero() {
        for invalid in ["1 + *", "1 + +", "1 + and"] {
            XCTAssertNil(AIMPSkinExpression(invalid)?.evaluate(variables: [:], unboundReadsZero: true), invalid)
        }
        XCTAssertEqual(AIMPSkinExpression("1 + Value1")?.evaluate(variables: [:], unboundReadsZero: true), 1,
                       "a valid unbound name still reads 0")
    }

    /// `and`, `or`, `xor` are Pascal's: bitwise on whole numbers, so logical on 0 and 1; a fraction
    /// (which Delphi refuses) is read by whether it is zero. The script engine uses the same core
    /// (`AIMPSkinScriptTests.testOperatorsAnswerAsBindingsDo`).
    func testLogicalOperatorsAreBitwiseOnWholeNumbers() {
        XCTAssertEqual(AIMPSkinExpression.evaluate("value xor 1", value: 2), 3, "Kenwood's speaker switch")
        XCTAssertEqual(AIMPSkinExpression.evaluate("value and 3", value: 6), 2)
        XCTAssertEqual(AIMPSkinExpression.evaluate("value or 1", value: 4), 5)
        XCTAssertEqual(AIMPSkinExpression.evaluate("(value=1) and (value<2)", value: 1), 1)
        XCTAssertEqual(AIMPSkinExpression.evaluate("value and 1", value: 0.5), 1)
        XCTAssertEqual(AIMPSkinExpression.evaluate("1 shl value", value: 3), 8)
    }

    /// An expression of exactly `tokenLimit` tokens parses; one more is refused, its tokens counted
    /// only up to the first past the limit.
    func testTheTokenLimitIsExact() {
        let limit = AIMPSkinExpression.tokenLimit
        // `1 + 1 + …`: n operands are 2n - 1 tokens.
        func chain(tokens: Int) -> String { Array(repeating: "1", count: (tokens + 1) / 2).joined(separator: " + ") }
        XCTAssertNotNil(AIMPSkinExpression(chain(tokens: limit - 1)), "\(limit - 1) tokens")
        XCTAssertNotNil(AIMPSkinExpression("-" + chain(tokens: limit - 1)), "exactly \(limit)")
        XCTAssertNil(AIMPSkinExpression(chain(tokens: limit + 1)), "one past")
        XCTAssertNil(AIMPSkinExpression(chain(tokens: 1_000_001)), "a long one, refused part-way")
    }

    /// The skin's own expressions that do not parse are known failures: not parsed again each time
    /// a control reads them, and still nil; text the skin never declared is compiled as asked.
    func testARejectedSkinExpressionIsKnown() {
        var names = AIMPSkinIndex.Names()
        names.compile("value1 +")
        names.compile("Value + 1")
        XCTAssertTrue(names.rejectedExpressions.contains("value1 +"))
        XCTAssertNil(names.expression("value1 +"))
        XCTAssertNotNil(names.expression("Value + 1"))
        XCTAssertNotNil(names.expression("Value * 2"), "compiled now")
    }

    func testCompiledOnceEvaluatesMany() throws {
        let expression = try XCTUnwrap(AIMPSkinExpression("value*2"))
        XCTAssertEqual((0..<4).compactMap { expression.evaluate(value: Double($0)) }, [0, 2, 4, 6])
    }
}
