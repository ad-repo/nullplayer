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

    /// Anything the evaluator cannot answer is nil, so the caller keeps the unshaped value.
    func testWhatEvaluatesToNil() {
        XCTAssertNil(AIMPSkinExpression("value +"), "incomplete syntax does not compile")
        XCTAssertNil(AIMPSkinExpression("(value"))
        XCTAssertNil(AIMPSkinExpression.evaluate("value / 0", value: 1))
        XCTAssertNil(AIMPSkinExpression.evaluate("value div 0", value: 1))
        XCTAssertNil(AIMPSkinExpression.evaluate("value2 + 1", value: 1), "an unknown variable")
        XCTAssertNil(AIMPSkinExpression.evaluate("min(1)", value: 0), "a call with the wrong arguments")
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

    func testCompiledOnceEvaluatesMany() throws {
        let expression = try XCTUnwrap(AIMPSkinExpression("value*2"))
        XCTAssertEqual((0..<4).compactMap { expression.evaluate(value: Double($0)) }, [0, 2, 4, 6])
    }
}
