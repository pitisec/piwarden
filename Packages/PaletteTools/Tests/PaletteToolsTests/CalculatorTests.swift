import Foundation
import Testing
@testable import PaletteTools

private typealias Unit = CalculatorSettings.AngleUnit

private struct ValueCase: Sendable, CustomTestStringConvertible {
    let text: String
    let unit: Unit
    let expected: Double
    init(_ text: String, _ unit: Unit, _ expected: Double) {
        self.text = text; self.unit = unit; self.expected = expected
    }
    var testDescription: String { "\(text) [\(unit.rawValue)] = \(expected)" }
}

private let valueCases: [ValueCase] = [
    .init("2+2", .degrees, 4), .init("2 + 3 * 4", .degrees, 14), .init("(2+3)*4", .degrees, 20),
    .init("10/4", .degrees, 2.5), .init("2^10", .degrees, 1024), .init("2^3^2", .degrees, 512),
    .init("-2^2", .degrees, -4), .init("2^-1", .degrees, 0.5), .init("--3", .degrees, 3),
    .init("1,5 + 2.5", .degrees, 4), .init(".5 + 5.", .degrees, 5.5), .init("1e3", .degrees, 1000),
    .init("2.5E-4", .degrees, 0.00025),
    .init("7 % 3", .degrees, 1), .init("7 mod 3", .degrees, 1), .init("-7 % 3", .degrees, -1),
    .init("7 % (1+2)", .degrees, 1),
    .init("50%", .degrees, 0.5), .init("15% * 80", .degrees, 12), .init("200 + 10%", .degrees, 220),
    .init("200 - 10%", .degrees, 180), .init("200 * 10%", .degrees, 20), .init("200 + 10% + 5", .degrees, 225),
    .init("50% 3", .degrees, 2),
    .init("2pi", .degrees, 2 * .pi), .init("2(3+4)", .degrees, 14), .init("(1+2)(3+4)", .degrees, 21),
    .init("2 sqrt(9)", .degrees, 6),
    .init("sqrt(16)", .degrees, 4), .init("abs(-3)", .degrees, 3), .init("ln(e)", .degrees, 1),
    .init("log(1000)", .degrees, 3),
    .init("round(2.5)", .degrees, 3), .init("round(-2.5)", .degrees, -3), .init("round(2.4)", .degrees, 2),
    .init("sin(90)", .degrees, 1), .init("cos(180)", .degrees, -1), .init("sin(180)", .degrees, 0),
    .init("tan(45)", .degrees, 1),
    .init("sin(pi/2)", .radians, 1), .init("sin(90°)", .radians, 1), .init("sin(90 deg)", .radians, 1),
    .init("sin(pi/2 rad)", .degrees, 1), .init("sin(45° + 45°)", .radians, 1),
    .init("SQRT(4) + PI - π", .degrees, 2), .init("5", .degrees, 5), .init("pi", .degrees, .pi),
    .init("e", .degrees, M_E),
    .init("1e", .degrees, M_E), .init("6 × 7", .degrees, 42), .init("8 ÷ 2", .degrees, 4),
    .init("5 − 3", .degrees, 2), .init("0.1 + 0.2", .degrees, 0.3),
    // extras: nbsp, middle dot, colon, nesting at the limit, radians tangent
    .init("2\u{00A0}+\u{00A0}2", .degrees, 4), .init("3 · 3", .degrees, 9), .init("8 : 2", .degrees, 4),
    .init("tan(90)", .radians, tan(90)),
    // signed percent stays a percent of the left side; `*`, `/`, `^`, functions and parentheses drop it
    .init("200 + -10%", .degrees, 180), .init("200 - -10%", .degrees, 220), .init("200 + (10%)", .degrees, 200.1),
    .init("5 * -10%", .degrees, -0.5), .init("-10%", .degrees, -0.1), .init("200 + +10%", .degrees, 220),
    // angle mark: kept by `*`, `/`, `+`, unary sign; dropped by functions and `^`
    .init("sin(2*45°)", .radians, 1), .init("sin(-90°)", .radians, -1), .init("sin(90°/2 + 45°)", .radians, 1),
    .init("sin(sin(90°))", .degrees, sin(.pi / 180)),
    .init("sin((90°)^1)", .degrees, sin((Double.pi / 2) * .pi / 180)),
]

private let nilCases: [String] = [
    "", " ", "2+", "(1", "1)", "sqrt", "sqrt()", "sqrt 9", "foo", "foo(1)", "1 2", "1 000", "1.234,5", "1,234.5",
    "1.2.3", "1/0", "7 % 0", "sqrt(-1)", "ln(0)", "log(-1)", "tan(90)", "9^9999", "1password", "e-mail", "2 +* 3",
    "%", "°", "\u{0}", "2+2\u{0}", "🙂", "a = 1",
    "1/9^9999", "1e999", "pi pi", "(1+2)(3+4)5", "2 deg 3", "mod 3", "7 mod", "(", ")",
]

private func close(_ a: Double, _ b: Double) -> Bool {
    b == 0 ? abs(a) <= 1e-12 : abs(a - b) <= 1e-12 * abs(b)
}

@Test(arguments: valueCases)
private func evaluatesValue(_ c: ValueCase) {
    let r = Calculator.evaluate(c.text, angleUnit: c.unit)
    #expect(r != nil, "\(c.text)")
    if let r { #expect(close(r, c.expected), "\(c.text) -> \(r)") }
}

@Test(arguments: nilCases)
private func rejectsInput(_ text: String) {
    #expect(Calculator.evaluate(text, angleUnit: .degrees) == nil)
}

private func nested(_ n: Int) -> String {
    String(repeating: "(", count: n) + "1" + String(repeating: ")", count: n)
}

@Test func nestingLimit() {
    #expect(Calculator.evaluate(nested(64), angleUnit: .degrees) == 1)
    #expect(Calculator.evaluate(nested(65), angleUnit: .degrees) == nil)
    func mixed(_ parens: Int) -> String {
        String(repeating: "abs(", count: 32) + String(repeating: "(", count: parens) + "1"
            + String(repeating: ")", count: parens + 32)
    }
    #expect(Calculator.evaluate(mixed(32), angleUnit: .degrees) == 1)
    #expect(Calculator.evaluate(mixed(33), angleUnit: .degrees) == nil)
    #expect(Calculator.evaluate(String(repeating: "-", count: 64) + "1", angleUnit: .degrees) == 1)
    #expect(Calculator.evaluate(String(repeating: "-", count: 65) + "1", angleUnit: .degrees) == nil)
}

@Test func hugeInputsReturnNil() {
    #expect(Calculator.evaluate(String(repeating: "(", count: 1000), angleUnit: .degrees) == nil)
    #expect(Calculator.evaluate(String(repeating: "-", count: 200) + "1", angleUnit: .degrees) == nil)
    let long = "1" + String(repeating: "+1", count: 5000)
    #expect(long.count > 256)
    #expect(Calculator.evaluate(long, angleUnit: .degrees) == nil)
    let max256 = "1" + String(repeating: "+1", count: 127)
    #expect(max256.count == 255)
    #expect(Calculator.evaluate(max256, angleUnit: .degrees) == 128)
}

@Test func lengthLimitCountsUnicodeScalars() {
    // 300 combining marks are one grapheme cluster but 301 scalars.
    let marks = "a" + String(repeating: "\u{0301}", count: 300)
    #expect(marks.count == 1)
    #expect(Calculator.evaluate(marks, angleUnit: .degrees) == nil)
    let exactly256 = "1" + String(repeating: "+1", count: 127) + " "
    #expect(exactly256.unicodeScalars.count == 256)
    #expect(Calculator.evaluate(exactly256, angleUnit: .degrees) == 128)
    #expect(Calculator.evaluate(exactly256 + " ", angleUnit: .degrees) == nil)
}

@Test func everyInputReturnsQuickly() {
    var inputs = valueCases.map(\.text) + nilCases
    inputs += [nested(1000), String(repeating: "(", count: 1000), "1" + String(repeating: "+1", count: 5000)]
    for text in inputs {
        let start = ContinuousClock.now
        _ = Calculator.evaluate(text, angleUnit: .degrees)
        #expect(ContinuousClock.now - start < .milliseconds(50), "\(text.prefix(30))")
    }
}

@Test func settingsDefaultsAndCoding() throws {
    #expect(CalculatorSettings.default == CalculatorSettings(numberFormat: .system, angleUnit: .degrees))
    let s = CalculatorSettings(numberFormat: .comma, angleUnit: .radians)
    let data = try JSONEncoder().encode(s)
    #expect(try JSONDecoder().decode(CalculatorSettings.self, from: data) == s)
}
