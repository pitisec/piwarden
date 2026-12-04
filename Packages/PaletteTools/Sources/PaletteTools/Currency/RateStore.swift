import Foundation
import Synchronization

/// Fetches the raw bytes behind a URL. The app implements it with `URLSession`; the core only
/// knows this protocol, so tests and hermetic modes never touch the network.
public protocol RateFetching: Sendable {
    func data(from url: URL) async throws -> Data
}

/// What one `RateStore.refresh()` call did.
public enum RefreshOutcome: Sendable, Equatable {
    /// Every source answered; the rates were merged and saved.
    case updated
    /// Some sources answered and some failed; what arrived was merged and saved.
    case partial
    /// Every source failed.
    case failed
    /// The calling task was cancelled before anything arrived.
    case cancelled
    /// Another refresh was already running; this call fetched nothing.
    case skipped
}

public enum RateStatus: Sendable, Equatable {
    case idle
    case fetching
    /// The last refresh got nothing from any source.
    case failed
}

/// Holds the exchange rates: reads and writes `rates.json`, fetches NBP table A, NBP table B and
/// open.er-api.com, and merges them by priority (`ExchangeRates.merging`).
///
/// `snapshot` is a lock-protected copy, readable synchronously from anywhere, so a query never
/// waits for a fetch. Requests carry nothing from the user; nothing is logged.
public actor RateStore {
    public static let nbpTableAURL = URL(string: "https://api.nbp.pl/api/exchangerates/tables/A/?format=json")!
    public static let nbpTableBURL = URL(string: "https://api.nbp.pl/api/exchangerates/tables/B/?format=json")!
    public static let openERURL = URL(string: "https://open.er-api.com/v6/latest/PLN")!

    private struct State {
        var rates = ExchangeRates()
        var status = RateStatus.idle
    }

    private let fileURL: URL?
    private let fetcher: any RateFetching
    private let state = Mutex(State())

    /// - Parameter fileURL: Where `rates.json` lives; nil = memory only.
    public init(fileURL: URL?, fetcher: any RateFetching) {
        self.fileURL = fileURL
        self.fetcher = fetcher
    }

    /// The current rates and fetch status, without waiting for the actor.
    public nonisolated var snapshot: (rates: ExchangeRates, status: RateStatus) {
        state.withLock { ($0.rates, $0.status) }
    }

    /// Reads `rates.json` if present and merges it under what is already in memory. A missing or
    /// unreadable file changes nothing. The file is cleaned like a response: codes uppercased,
    /// PLN and rates that are not finite and positive dropped.
    public func load() async {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let saved = try? Self.decoder.decode(ExchangeRates.self, from: data)
        else { return }
        let clean = ExchangeRates().merging(ExchangeRates(rates: saved.rates.filter { _, rate in
            rate.plnPerUnit.isFinite && rate.plnPerUnit > 0
        }))
        state.withLock { $0.rates = clean.merging($0.rates) }
    }

    /// Fetches the three sources in parallel and applies whatever succeeded onto the current rates
    /// (`ExchangeRates.refreshed`: a source that answered replaces its list, a failing source keeps
    /// its previous rates). Saves when anything succeeded. Status is
    /// `.fetching` meanwhile, then `.failed` only when all three failed, else `.idle`; a refresh
    /// whose task was cancelled before anything arrived goes back to `.idle`.
    /// A call while another refresh runs returns `.skipped` at once.
    @discardableResult
    public func refresh() async -> RefreshOutcome {
        let started = state.withLock { state -> Bool in
            guard state.status != .fetching else { return false }
            state.status = .fetching
            return true
        }
        guard started else { return .skipped }

        let fetcher = fetcher
        async let tableA = Self.fetch(Self.nbpTableAURL, fetcher) { try RateParsers.nbp($0, table: .nbpA) }
        async let tableB = Self.fetch(Self.nbpTableBURL, fetcher) { try RateParsers.nbp($0, table: .nbpB) }
        async let openER = Self.fetch(Self.openERURL, fetcher) { try RateParsers.openER($0) }
        let answers: [(RateSource, ExchangeRates?)] = await [(.nbpA, tableA), (.nbpB, tableB), (.openER, openER)]
        var fetched: [RateSource: ExchangeRates] = [:]
        for case let (source, rates?) in answers { fetched[source] = rates }

        let cancelled = Task.isCancelled
        let merged = state.withLock { state -> ExchangeRates? in
            guard !fetched.isEmpty else {
                state.status = cancelled ? .idle : .failed
                return nil
            }
            state.rates = state.rates.refreshed(with: fetched)
            state.status = .idle
            return state.rates
        }
        guard let merged else { return cancelled ? .cancelled : .failed }
        save(merged)
        return fetched.count == answers.count ? .updated : .partial
    }

    // MARK: - Implementation

    private static func fetch(
        _ url: URL, _ fetcher: any RateFetching, parse: @Sendable (Data) throws -> ExchangeRates
    ) async -> ExchangeRates? {
        guard let data = try? await fetcher.data(from: url) else { return nil }
        return try? parse(data)
    }

    /// Atomic write; a failure keeps the previous file and is not reported (rates are refetched).
    private func save(_ rates: ExchangeRates) {
        guard let fileURL, let data = try? Self.encoder.encode(rates) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
