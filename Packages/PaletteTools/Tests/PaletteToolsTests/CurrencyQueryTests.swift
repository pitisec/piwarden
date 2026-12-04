import Foundation
import Testing
@testable import PaletteTools

private func parse(_ text: String) -> CurrencyQuery? {
    CurrencyQuery.parse(text, angleUnit: .degrees, isKnown: { CurrencyQuery.isoCodes.contains($0) })
}

private struct ParseCase: Sendable, CustomStringConvertible {
    let text: String
    let amount: Double
    let source: String
    let target: String?
    var description: String { text }
}

private let matching: [ParseCase] = [
    ParseCase(text: "12 usd in pln", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "12usd to PLN", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "12 USD na pln", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "12 usd w pln", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "12 usd IN pln", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "  12   usd  in   pln  ", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "12,5 eur in usd", amount: 12.5, source: "EUR", target: "USD"),
    ParseCase(text: "12.5 eur in usd", amount: 12.5, source: "EUR", target: "USD"),
    ParseCase(text: "$12 in pln", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "$ 12 in pln", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "12 $ in pln", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "12$ in pln", amount: 12, source: "USD", target: "PLN"),
    ParseCase(text: "12 € in zł", amount: 12, source: "EUR", target: "PLN"),
    ParseCase(text: "€12 to $", amount: 12, source: "EUR", target: "USD"),
    ParseCase(text: "12zł in eur", amount: 12, source: "PLN", target: "EUR"),
    ParseCase(text: "12 ZŁ in eur", amount: 12, source: "PLN", target: "EUR"),
    ParseCase(text: "12 £", amount: 12, source: "GBP", target: nil),
    ParseCase(text: "£12", amount: 12, source: "GBP", target: nil),
    ParseCase(text: "12 usd", amount: 12, source: "USD", target: nil),
    ParseCase(text: "12pln", amount: 12, source: "PLN", target: nil),
    ParseCase(text: "12*3 usd in pln", amount: 36, source: "USD", target: "PLN"),
    ParseCase(text: "(2+3)usd in pln", amount: 5, source: "USD", target: "PLN"),
    ParseCase(text: "-5 usd in pln", amount: -5, source: "USD", target: "PLN"),
]


private let notMatching: [String] = [
    "", "   ", "12 abc in pln", "12 usd in abc", "12*3", "12", "$uuid", "$int 2 5", "$int(2,5)",
    "$pesel 30 m", "$pi", "$e", "t git", "t usd", "f report", "clip foo", "usd in pln", "usd",
    "12 usd in", "12 usd to", "12 usd w", "12 in pln", "in pln", "$", "12 $usd", "$12 usd",
    "12 usd in pln eur", "12 usdx", "12 susd", "12 xusd in pln", "12 deg", "abc 12 usd",
]

struct CurrencyQueryTests {
    @Test(arguments: matching)
    private func parsesConversion(_ row: ParseCase) {
        #expect(parse(row.text) == CurrencyQuery(amount: row.amount, source: row.source, target: row.target))
    }

    @Test(arguments: notMatching)
    private func rejectsNonConversion(_ text: String) {
        #expect(parse(text) == nil)
    }

    @Test func unknownCodesDependOnIsKnown() {
        let onlyABC = CurrencyQuery.parse("12 abc in pln", angleUnit: .degrees, isKnown: { $0 == "ABC" || $0 == "PLN" })
        #expect(onlyABC == CurrencyQuery(amount: 12, source: "ABC", target: "PLN"))
        let none = CurrencyQuery.parse("12 usd in pln", angleUnit: .degrees, isKnown: { _ in false })
        #expect(none == nil)
    }

    @Test func symbolsDoNotNeedIsKnown() {
        let query = CurrencyQuery.parse("$12 in zł", angleUnit: .degrees, isKnown: { _ in false })
        #expect(query == CurrencyQuery(amount: 12, source: "USD", target: "PLN"))
    }

    @Test func angleUnitReachesTheCalculator() {
        let degrees = CurrencyQuery.parse("sin(90) usd", angleUnit: .degrees, isKnown: { _ in true })
        #expect(degrees?.amount == 1)
        let radians = CurrencyQuery.parse("sin(90) usd", angleUnit: .radians, isKnown: { _ in true })
        #expect(radians?.amount != 1)
    }

    @Test func isoListCoversCommonCodes() {
        for code in ["PLN", "USD", "EUR", "GBP", "CHF", "JPY", "XDR", "UAH"] {
            #expect(CurrencyQuery.isoCodes.contains(code))
        }
        #expect(!CurrencyQuery.isoCodes.contains("ABC"))
        #expect(CurrencyQuery.isoCodes.allSatisfy { $0.count == 3 && $0 == $0.uppercased() })
    }
}
