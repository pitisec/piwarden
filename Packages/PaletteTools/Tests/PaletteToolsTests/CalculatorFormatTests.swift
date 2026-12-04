import Foundation
import Testing
@testable import PaletteTools

private let pl = CalculatorFormat.Separators(decimal: ",", grouping: "\u{00A0}")
private let us = CalculatorFormat.Separators(decimal: ".", grouping: ",")

private struct Row: Sendable, CustomStringConvertible {
    let value: Double
    let format: CalculatorSettings.NumberFormat
    let system: CalculatorFormat.Separators
    let display: String
    let copy: String
    var description: String { "\(value) \(format)" }
}

private let rows: [Row] = [
    Row(value: 1234.5, format: .dot, system: pl, display: "1234.5", copy: "1234.5"),
    Row(value: 12345.5, format: .dot, system: pl, display: "12345.5", copy: "12345.5"),
    Row(value: 1234.5, format: .comma, system: us, display: "1234,5", copy: "1234,5"),
    Row(value: 12345.5, format: .comma, system: us, display: "12\u{202F}345,5", copy: "12345,5"),
    Row(value: 1234567.25, format: .system, system: pl, display: "1\u{00A0}234\u{00A0}567,25", copy: "1234567,25"),
    Row(value: 1234567.25, format: .system, system: us, display: "1,234,567.25", copy: "1234567.25"),
    Row(value: 0.1 + 0.2, format: .dot, system: us, display: "0.3", copy: "0.3"),
    Row(value: 1.0 / 3, format: .dot, system: us, display: "0.3333333333", copy: "0.3333333333"),
    Row(value: 2.0 / 3, format: .comma, system: us, display: "0,6666666667", copy: "0,6666666667"),
    Row(value: -0.0, format: .dot, system: us, display: "0", copy: "0"),
    Row(value: 4, format: .dot, system: us, display: "4", copy: "4"),
    Row(value: -12345, format: .system, system: us, display: "-12,345", copy: "-12345"),
    Row(value: 1.5e15, format: .dot, system: us, display: "1.5e15", copy: "1.5e15"),
    Row(value: 2.5e-10, format: .comma, system: us, display: "2,5e-10", copy: "2,5e-10"),
    Row(value: 123456789012, format: .dot, system: us, display: "123456789012", copy: "123456789012"),
    Row(value: 999999999999999, format: .dot, system: us, display: "1e15", copy: "1e15"),
    // Beyond the brief's table: grouping edge, exponent in a grouped format, tiny and negative.
    Row(value: 1000, format: .system, system: us, display: "1000", copy: "1000"),
    Row(value: 10000, format: .system, system: us, display: "10,000", copy: "10000"),
    Row(value: 1.5e15, format: .system, system: pl, display: "1,5e15", copy: "1,5e15"),
    Row(value: -2.5e-10, format: .dot, system: pl, display: "-2.5e-10", copy: "-2.5e-10"),
    Row(value: 1e-9, format: .dot, system: us, display: "0.000000001", copy: "0.000000001"),
    Row(value: -0.5, format: .comma, system: us, display: "-0,5", copy: "-0,5"),
    // Rounding boundaries: the exponent is decided after rounding to 12 significant digits.
    Row(value: 9.99999999999999, format: .dot, system: us, display: "10", copy: "10"),
    Row(value: 0.99999999999999, format: .dot, system: us, display: "1", copy: "1"),
    Row(value: -9.99999999999999, format: .dot, system: us, display: "-10", copy: "-10"),
    Row(value: 999999.99999999999, format: .dot, system: us, display: "1000000", copy: "1000000"),
    Row(value: 999999999999500, format: .dot, system: us, display: "1e15", copy: "1e15"),
    Row(value: 1e15, format: .dot, system: us, display: "1e15", copy: "1e15"),
    Row(value: 9.9999999999e-10, format: .dot, system: us, display: "9.9999999999e-10", copy: "9.9999999999e-10"),
    Row(value: 100000, format: .system, system: CalculatorFormat.Separators(decimal: ".", grouping: ""),
        display: "100000", copy: "100000"),
]

@Test(arguments: rows)
private func formatsDisplayAndCopyText(_ row: Row) {
    #expect(CalculatorFormat.display(row.value, format: row.format, system: row.system) == row.display)
    #expect(CalculatorFormat.copyText(row.value, format: row.format, system: row.system) == row.copy)
}

@Test func plainTextIsAlwaysDotWithoutGrouping() {
    #expect(CalculatorFormat.plainText(1234567.25) == "1234567.25")
    #expect(CalculatorFormat.plainText(-0.0) == "0")
}

@Test func copiedTextsContainNoWhitespace() {
    for row in rows {
        let copy = CalculatorFormat.copyText(row.value, format: row.format, system: row.system)
        let plain = CalculatorFormat.plainText(row.value)
        for text in [copy, plain] {
            #expect(text.unicodeScalars.allSatisfy { !$0.properties.isWhitespace }, "\(row)")
        }
    }
}

@Test func separatorsReadTheLocale() {
    #expect(CalculatorFormat.Separators(locale: Locale(identifier: "pl_PL")).decimal == ",")
    #expect(CalculatorFormat.Separators(locale: Locale(identifier: "en_US")) == us)
}

@Test func unreadableSystemSeparatorsFallBackToDot() {
    // Only "." and "," can be read back by the parser; anything else falls back to "." without grouping.
    let arabic = CalculatorFormat.Separators(rawDecimal: "\u{066B}", rawGrouping: "\u{066C}")
    #expect(arabic == CalculatorFormat.Separators(decimal: ".", grouping: ""))
    #expect(CalculatorFormat.Separators(rawDecimal: ",", rawGrouping: ".") == CalculatorFormat.Separators(decimal: ",", grouping: "."))
    #expect(CalculatorFormat.Separators(rawDecimal: ".", rawGrouping: "\u{202F}") == CalculatorFormat.Separators(decimal: ".", grouping: "\u{202F}"))
    let fromLocale = CalculatorFormat.Separators(locale: Locale(identifier: "ar_SA"))
    #expect(fromLocale.decimal == "." || fromLocale.decimal == ",")
}
