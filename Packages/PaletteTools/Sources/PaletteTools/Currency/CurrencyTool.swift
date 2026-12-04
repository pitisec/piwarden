import Foundation

/// Currency: text typed in Tools without a prefix that is an amount with currencies (`12 usd in pln`, `$12`,
/// `12*3 eur to gbp`; no target: PLN) gives one row with the converted amount. Return copies the number,
/// Option-Return the number with the currency code. Reads the rates from `RateStore.snapshot`, so a query never
/// waits for the network; the refresher starts on the first use of Tools. From nextsol's `CurrencyProvider`, with its
/// default settings.
public struct CurrencyTool: PaletteTool {
    public let id = "currency"
    public let prefixes: [String] = []
    public let answersWithoutPrefix = true
    public let symbol = "dollarsign.arrow.circlepath"
    public var name: String { String(localized: "Currency", bundle: .module) }
    public var summary: String { String(localized: "Type an amount with currencies, like 12 usd in pln, $12 or 12*3 eur to gbp", bundle: .module) }

    private let store: RateStore
    private let refresh: Refresh?
    private let settings: @Sendable () -> (CurrencySettings, CalculatorSettings)
    private let access: any ClipboardTextAccess
    private let separators: CalculatorFormat.Separators
    private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - fetchesRates: Whether `toolsDidOpen()` starts a `RateRefresher` (the first time it is built); false: the
    ///     rates are never fetched (tests).
    ///   - onRatesChange: Told after the saved rates were read and after each refresh, so an open palette can ask again.
    ///   - settings: Read on every query; nextsol's defaults unless a test says otherwise.
    ///   - separators: The system separators, used when the number format is `.system`.
    public init(store: RateStore, fetchesRates: Bool = true, onRatesChange: @escaping @MainActor @Sendable () -> Void = {},
                settings: @escaping @Sendable () -> (CurrencySettings, CalculatorSettings) = { (.default, .default) },
                access: any ClipboardTextAccess,
                separators: CalculatorFormat.Separators = .init(locale: .current),
                now: @escaping @Sendable () -> Date = Date.init) {
        self.store = store
        refresh = fetchesRates ? Refresh(store: store, onChange: onRatesChange) : nil
        self.settings = settings
        self.access = access
        self.separators = separators
        self.now = now
    }

    /// The first use of Tools starts fetching the rates (never at launch); later calls change nothing.
    public func toolsDidOpen() {
        guard let refresh else { return }
        Task { @MainActor in refresh.start() }
    }

    /// Stops fetching the rates (the tool, or all of them, turned off); the next `toolsDidOpen()` starts again.
    @MainActor public func stopRefreshing() {
        refresh?.stop()
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let title = String(localized: "Currency", bundle: .module)
        guard query.prefix == nil else { return ToolSection(title: title, rows: []) }
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let (currency, calculator) = settings()
        let (rates, status) = store.snapshot
        guard let parsed = CurrencyQuery.parse(text, angleUnit: calculator.angleUnit, isKnown: { code in
            CurrencyQuery.isoCodes.contains(code) || rates.rates[code] != nil
        }) else { return ToolSection(title: title, rows: []) }

        let source = parsed.source
        let target = parsed.target ?? currency.defaultTarget
        // The same currency needs no rate, so it answers even before any rate arrived.
        guard source == target || !rates.rates.isEmpty else {
            let message = status == .failed ? String(localized: "No exchange rates, check the connection", bundle: .module)
                : String(localized: "Fetching rates…", bundle: .module)
            return ToolSection(title: title, rows: [statusRow(message)])
        }
        if source != target, let missing = [source, target].first(where: { rates.rate($0) == nil }) {
            return ToolSection(title: title, rows: [statusRow(String(localized: "No rate for \(missing)", bundle: .module))])
        }
        guard let value = rates.convert(parsed.amount, from: source, to: target),
              let unitRate = rates.convert(1, from: source, to: target)
        else { return ToolSection(title: title, rows: []) }

        let format = calculator.numberFormat
        let copyText = CurrencyFormat.copyAmount(value, format: format, system: separators)
        return ToolSection(title: title, rows: [
            ToolResult(
                id: "result",
                title: CurrencyFormat.amount(value, format: format, system: separators) + " " + target,
                subtitle: caption(source: source, target: target, unitRate: unitRate, rates: rates, format: format),
                symbol: symbol,
                returnTitle: String(localized: "Copy", bundle: .module),
                alternate: ToolAction(title: String(localized: "Copy with currency code", bundle: .module), perform: copying(copyText + " " + target)),
                perform: copying(copyText))
        ])
    }

    // MARK: - Implementation

    /// The refresher, built on the main actor the first time Tools open, so building the tool needs no main actor.
    @MainActor private final class Refresh {
        private let store: RateStore
        private let onChange: @MainActor @Sendable () -> Void
        private var refresher: RateRefresher?

        nonisolated init(store: RateStore, onChange: @escaping @MainActor @Sendable () -> Void) {
            self.store = store
            self.onChange = onChange
        }

        func start() {
            if refresher == nil {
                let refresher = RateRefresher(store: store)
                refresher.onChange = onChange
                self.refresher = refresher
            }
            refresher?.setEnabled(true)
        }

        func stop() {
            refresher?.setEnabled(false)
        }
    }

    /// Informs only: Return does nothing.
    private func statusRow(_ title: String) -> ToolResult {
        ToolResult(id: "status", title: title, symbol: symbol, perform: nil)
    }

    /// Writes `text` to the clipboard as plain text, and the palette says so as it closes.
    private func copying(_ text: String) -> @MainActor @Sendable () async -> ToolOutcome {
        let access = access
        return {
            access.write(text)
            return .dismiss(flash: String(localized: "Copied", bundle: .module))
        }
    }

    /// How old a rate may get before the caption calls it stale: table B is published weekly, so it gets two extra days.
    private static func staleAfter(_ source: RateSource) -> TimeInterval {
        source == .nbpB ? 9 * 86_400 : 7 * 86_400
    }

    /// `1 USD = 4,0819 PLN · NBP, 24.11.2026`. Source and date come from the non-PLN side(s): a
    /// cross pair names both sources (NBP first) and takes the older date. The rate is stale when
    /// either side is older than its source's limit (`staleAfter`).
    private func caption(
        source: String, target: String, unitRate: Double, rates: ExchangeRates,
        format: CalculatorSettings.NumberFormat
    ) -> String {
        let separators = CalculatorFormat.separators(for: format, system: separators)
        var caption = "1 \(source) = \(Self.rateText(unitRate, separators: separators)) \(target)"
        guard source != target else { return caption }
        let sides = [source, target]
            .filter { $0 != ExchangeRates.base }
            .compactMap { rates.rates[$0] }
            .sorted { $0.source.priority < $1.source.priority }
        guard let oldest = sides.map(\.date).min() else { return caption }

        var labels: [String] = []
        for side in sides where !labels.contains(side.source.displayName) {
            labels.append(side.source.displayName)
        }
        caption += " · \(labels.joined(separator: " + ")), \(Self.dayText(oldest))"
        let now = now()
        if sides.contains(where: { now.timeIntervalSince($0.date) > Self.staleAfter($0.source) }) {
            caption += " · " + String(localized: "rate out of date", bundle: .module)
        }
        return caption
    }

    /// Four decimal places with the given separators (grouped like the calculator); below 1, four
    /// significant digits (at least four decimals), so a weak currency never reads as zero.
    private static func rateText(_ rate: Double, separators: CalculatorFormat.Separators) -> String {
        let rate = rate.isFinite ? rate : 0
        let magnitude = abs(rate)
        var fractionDigits = rateDecimals
        if magnitude > 0, magnitude < 1 {
            let leadingZeros = -Int(floor(log10(magnitude))) - 1
            fractionDigits = min(max(rateDecimals, leadingZeros + rateSignificantDigits), rateMaxDecimals)
        }
        let fixed = String(format: "%.\(fractionDigits)f", rate)
        let parts = fixed.split(separator: ".", omittingEmptySubsequences: false)
        let integer = CalculatorFormat.group(String(parts[0]), with: separators.grouping)
        guard parts.count > 1 else { return integer }
        var fraction = String(parts[1])
        while fraction.count > rateDecimals, fraction.hasSuffix("0") { fraction.removeLast() }
        return integer + separators.decimal + fraction
    }

    private static let rateDecimals = 4
    private static let rateSignificantDigits = 4
    private static let rateMaxDecimals = 12

    /// `dd.MM.yyyy` in UTC (NBP dates are stored as midnight UTC).
    private static func dayText(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%02d.%02d.%04d", c.day ?? 0, c.month ?? 0, c.year ?? 0)
    }
}
