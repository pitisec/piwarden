import Foundation

/// Where a rate came from, in priority order (earlier wins when merging).
public enum RateSource: String, Codable, Sendable, CaseIterable {
    case nbpA, nbpB, openER

    /// Shown in the row caption.
    public var displayName: String {
        switch self {
        case .nbpA, .nbpB: "NBP"
        case .openER: "open.er-api.com"
        }
    }

    /// Lower is better.
    var priority: Int {
        switch self {
        case .nbpA: 0
        case .nbpB: 1
        case .openER: 2
        }
    }
}

/// The value of one unit of a currency in złoty, with its source and effective date.
public struct ExchangeRate: Codable, Sendable, Equatable {
    public var plnPerUnit: Double
    public var source: RateSource
    public var date: Date

    public init(plnPerUnit: Double, source: RateSource, date: Date) {
        self.plnPerUnit = plnPerUnit
        self.source = source
        self.date = date
    }
}

/// Rates to PLN keyed by uppercased ISO code. PLN itself is implicit (1.0) and never stored;
/// pairs without złoty are converted through PLN.
public struct ExchangeRates: Codable, Sendable, Equatable {
    public static let base = "PLN"

    public var rates: [String: ExchangeRate]

    public init(rates: [String: ExchangeRate] = [:]) {
        self.rates = rates
    }

    /// Case-insensitive. PLN gives a synthetic 1.0 dated like the newest stored rate
    /// (nil when nothing is stored, so "no rates" stays visible to callers).
    public func rate(_ code: String) -> ExchangeRate? {
        let code = code.uppercased()
        guard code == Self.base else { return rates[code] }
        guard let newest = rates.values.map(\.date).max() else { return nil }
        return ExchangeRate(plnPerUnit: 1, source: .nbpA, date: newest)
    }

    /// The same code gives `amount` back, even without rates; nil when a code has no rate.
    public func convert(_ amount: Double, from: String, to: String) -> Double? {
        let from = from.uppercased(), to = to.uppercased()
        if from == to { return amount }
        guard let source = plnPerUnit(from), let target = plnPerUnit(to), target > 0 else { return nil }
        let result = amount * source / target
        return result.isFinite ? result : nil
    }

    /// Merge by priority nbpA > nbpB > openER; a newer fetch of the same source replaces it.
    /// Codes missing from `other` are kept; incoming codes are uppercased.
    public func merging(_ other: ExchangeRates) -> ExchangeRates {
        var merged = rates
        for (rawCode, incoming) in other.rates {
            let code = rawCode.uppercased()
            guard code != Self.base else { continue }
            guard let current = merged[code] else {
                merged[code] = incoming
                continue
            }
            if incoming.source.priority < current.source.priority
                || (incoming.source == current.source && incoming.date >= current.date) {
                merged[code] = incoming
            }
        }
        return ExchangeRates(rates: merged)
    }

    /// Applies one refresh. Each entry is a source that answered, and its list is taken as that
    /// source's complete current list: stored codes of that source the list omits are dropped
    /// first (so a code NBP stopped quoting, or moved from table A to B, falls back to the next
    /// source), then all lists are merged by priority. A source missing from `fresh` (it failed)
    /// keeps its previous rates.
    public func refreshed(with fresh: [RateSource: ExchangeRates]) -> ExchangeRates {
        var kept = rates
        for (source, list) in fresh {
            let quoted = Set(list.rates.keys.map { $0.uppercased() })
            kept = kept.filter { code, rate in rate.source != source || quoted.contains(code) }
        }
        return RateSource.allCases
            .compactMap { fresh[$0] }
            .reduce(ExchangeRates(rates: kept)) { $0.merging($1) }
    }

    private func plnPerUnit(_ code: String) -> Double? {
        code == Self.base ? 1 : rates[code]?.plnPerUnit
    }
}
