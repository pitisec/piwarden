import Foundation
import Testing
@testable import PaletteTools

private let day1 = Date(timeIntervalSince1970: 1_790_000_000)
private let day2 = day1.addingTimeInterval(86_400)

private func rate(_ pln: Double, _ source: RateSource, _ date: Date = day1) -> ExchangeRate {
    ExchangeRate(plnPerUnit: pln, source: source, date: date)
}

private let sample = ExchangeRates(rates: [
    "USD": rate(4.0, .nbpA),
    "EUR": rate(4.4, .nbpA, day2),
])












// MARK: - Formatting

private let pl = CalculatorFormat.Separators(decimal: ",", grouping: "\u{00A0}")
private let us = CalculatorFormat.Separators(decimal: ".", grouping: ",")

private struct FormatRow: Sendable, CustomStringConvertible {
    let value: Double
    let format: CalculatorSettings.NumberFormat
    let system: CalculatorFormat.Separators
    let display: String
    let copy: String
    var description: String { "\(value) \(format)" }
}

private let formatRows: [FormatRow] = [
    FormatRow(value: 48.98, format: .system, system: pl, display: "48,98", copy: "48,98"),
    FormatRow(value: 48.98, format: .dot, system: pl, display: "48.98", copy: "48.98"),
    FormatRow(value: 48.9, format: .system, system: pl, display: "48,90", copy: "48,90"),
    FormatRow(value: 48, format: .system, system: us, display: "48.00", copy: "48.00"),
    FormatRow(value: 48.987, format: .system, system: us, display: "48.99", copy: "48.99"),
    FormatRow(value: 0.012345, format: .system, system: pl, display: "0,01235", copy: "0,01235"),
    FormatRow(value: 0.5, format: .system, system: pl, display: "0,50", copy: "0,50"),
    FormatRow(value: 0.012, format: .system, system: pl, display: "0,012", copy: "0,012"),
    FormatRow(value: 0.2449, format: .dot, system: pl, display: "0.2449", copy: "0.2449"),
    FormatRow(value: 0.99996, format: .dot, system: pl, display: "1.00", copy: "1.00"),
    FormatRow(value: -0.012345, format: .dot, system: pl, display: "-0.01235", copy: "-0.01235"),
    FormatRow(value: 0, format: .system, system: pl, display: "0,00", copy: "0,00"),
    FormatRow(value: -0.0, format: .system, system: pl, display: "0,00", copy: "0,00"),
    FormatRow(value: 1234.5, format: .system, system: pl, display: "1234,50", copy: "1234,50"),
    FormatRow(value: 1234567.5, format: .system, system: pl, display: "1\u{00A0}234\u{00A0}567,50", copy: "1234567,50"),
    FormatRow(value: 1234567.5, format: .system, system: us, display: "1,234,567.50", copy: "1234567.50"),
    FormatRow(value: 1234567.5, format: .comma, system: us, display: "1\u{202F}234\u{202F}567,50", copy: "1234567,50"),
    FormatRow(value: 1234567.5, format: .dot, system: pl, display: "1234567.50", copy: "1234567.50"),
    FormatRow(value: -12345, format: .system, system: us, display: "-12,345.00", copy: "-12345.00"),
]



private extension Double {
    func isApproximately(_ other: Double) -> Bool { abs(self - other) < 1e-9 }
}

struct ExchangeRatesTests {
    @Test func convertsToAndFromPLN() throws {
        #expect(try #require(sample.convert(12, from: "USD", to: "PLN")).isApproximately(48))
        #expect(try #require(sample.convert(44, from: "PLN", to: "EUR")).isApproximately(10))
    }

    @Test func convertsCrossViaPLN() throws {
        #expect(try #require(sample.convert(11, from: "USD", to: "EUR")).isApproximately(10))
    }

    @Test func codesAreCaseInsensitive() throws {
        #expect(try #require(sample.convert(12, from: "usd", to: "pln")).isApproximately(48))
    }

    @Test func sameCodeReturnsAmount() {
        #expect(sample.convert(12, from: "USD", to: "USD") == 12)
        #expect(sample.convert(12, from: "PLN", to: "PLN") == 12)
        #expect(ExchangeRates(rates: [:]).convert(7, from: "ABC", to: "abc") == 7)
    }

    @Test func unknownCodeGivesNil() {
        #expect(sample.convert(12, from: "ABC", to: "PLN") == nil)
        #expect(sample.convert(12, from: "USD", to: "ABC") == nil)
    }

    @Test func plnIsSyntheticWithNewestDate() {
        #expect(sample.rate("PLN") == ExchangeRate(plnPerUnit: 1, source: .nbpA, date: day2))
        #expect(sample.rate("pln")?.plnPerUnit == 1)
        #expect(ExchangeRates(rates: [:]).rate("PLN") == nil)
        #expect(sample.rate("usd") == rate(4.0, .nbpA))
        #expect(sample.rate("ABC") == nil)
    }

    @Test func mergePrefersHigherPrioritySource() {
        let base = ExchangeRates(rates: [
            "USD": rate(4.0, .nbpA),
            "AFN": rate(0.05, .nbpB),
            "BTN": rate(0.04, .openER),
        ])
        let incoming = ExchangeRates(rates: [
            "USD": rate(4.1, .openER, day2),   // loses to nbpA despite being newer
            "AFN": rate(0.06, .nbpA),          // nbpA beats nbpB
            "BTN": rate(0.03, .nbpB),          // nbpB beats openER
            "XYZ": rate(1.5, .openER),         // new code is added
        ])
        let merged = base.merging(incoming)
        #expect(merged.rates == [
            "USD": rate(4.0, .nbpA),
            "AFN": rate(0.06, .nbpA),
            "BTN": rate(0.03, .nbpB),
            "XYZ": rate(1.5, .openER),
        ])
        // Lower-priority sources never override higher ones, in either direction.
        #expect(incoming.merging(base).rates["USD"] == rate(4.0, .nbpA))
        #expect(incoming.merging(base).rates["BTN"] == rate(0.03, .nbpB))
    }

    @Test func newerFetchOfSameSourceReplaces() {
        let base = ExchangeRates(rates: ["USD": rate(4.0, .nbpA), "EUR": rate(4.4, .nbpA)])
        let newer = ExchangeRates(rates: ["USD": rate(4.2, .nbpA, day2)])
        let merged = base.merging(newer)
        #expect(merged.rates["USD"] == rate(4.2, .nbpA, day2))
        #expect(merged.rates["EUR"] == rate(4.4, .nbpA))   // kept, not in the new fetch
        #expect(newer.merging(base).rates["USD"] == rate(4.2, .nbpA, day2))   // older same-source loses
    }

    @Test func refreshDropsCodesASourceNoLongerQuotes() {
        let stored = ExchangeRates(rates: ["USD": rate(4.0, .nbpA), "RUB": rate(0.05, .nbpA)])
        let refreshed = stored.refreshed(with: [
            .nbpA: ExchangeRates(rates: ["USD": rate(4.1, .nbpA, day2)]),
            .openER: ExchangeRates(rates: ["RUB": rate(0.04, .openER, day2), "USD": rate(4.2, .openER, day2)]),
        ])
        #expect(refreshed.rates == ["USD": rate(4.1, .nbpA, day2), "RUB": rate(0.04, .openER, day2)])
    }

    @Test func refreshMovesACodeFromTableAToTableB() {
        let stored = ExchangeRates(rates: ["USD": rate(4.0, .nbpA), "XYZ": rate(0.5, .nbpA)])
        let refreshed = stored.refreshed(with: [
            .nbpA: ExchangeRates(rates: ["USD": rate(4.1, .nbpA, day2)]),
            .nbpB: ExchangeRates(rates: ["xyz": rate(0.6, .nbpB, day2)]),
        ])
        #expect(refreshed.rates["XYZ"] == rate(0.6, .nbpB, day2))
    }

    @Test func refreshKeepsTheRatesOfAFailedSource() {
        let stored = ExchangeRates(rates: ["USD": rate(4.0, .nbpA), "AFN": rate(0.05, .nbpB)])
        // Table B failed, so it is not in the refresh at all.
        let refreshed = stored.refreshed(with: [.nbpA: ExchangeRates(rates: ["USD": rate(4.1, .nbpA, day2)])])
        #expect(refreshed.rates == ["USD": rate(4.1, .nbpA, day2), "AFN": rate(0.05, .nbpB)])
        #expect(stored.refreshed(with: [:]) == stored)
    }

    @Test func mergeNeverStoresPLN() {
        let merged = sample.merging(ExchangeRates(rates: ["PLN": rate(1, .openER)]))
        #expect(merged.rates["PLN"] == nil)
    }

    @Test func mergeUppercasesIncomingCodes() {
        let merged = sample.merging(ExchangeRates(rates: [
            "usd": rate(4.2, .nbpA, day2),
            "chf": rate(4.6, .nbpA),
            "pln": rate(1, .openER),
        ]))
        #expect(merged.rates["USD"] == rate(4.2, .nbpA, day2))
        #expect(merged.rates["CHF"] == rate(4.6, .nbpA))
        #expect(merged.rates.keys.allSatisfy { $0 == $0.uppercased() })
        #expect(merged.rates["PLN"] == nil)
    }

    @Test func roundTripsThroughJSON() throws {
        let data = try JSONEncoder().encode(sample)
        #expect(try JSONDecoder().decode(ExchangeRates.self, from: data) == sample)
    }

    @Test func sourceDisplayNames() {
        #expect(RateSource.nbpA.displayName == "NBP")
        #expect(RateSource.nbpB.displayName == "NBP")
        #expect(RateSource.openER.displayName == "open.er-api.com")
    }

    @Test(arguments: formatRows)
    private func formatsAmounts(_ row: FormatRow) {
        #expect(CurrencyFormat.amount(row.value, format: row.format, system: row.system) == row.display)
        #expect(CurrencyFormat.copyAmount(row.value, format: row.format, system: row.system) == row.copy)
    }

    @Test func nonFiniteFormatsAsZero() {
        #expect(CurrencyFormat.amount(.infinity, format: .dot, system: us) == "0.00")
        #expect(CurrencyFormat.amount(.nan, format: .dot, system: us) == "0.00")
    }
}
