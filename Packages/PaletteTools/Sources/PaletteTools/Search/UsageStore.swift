import Foundation

/// Remembers which results the user picked for which queries, so search can boost them.
public protocol UsageStore: Sendable {
    func record(query: String, resultID: String, at date: Date) async
    /// All boosts relevant to `query`, keyed by resultID, each 0...1. Missing key = 0.
    func boosts(forQuery query: String, now: Date) async -> [String: Double]
}

/// Volatile store. Choices are aggregated per (normalized query, result) into a weight that
/// halves every 14 days. An entry recorded for query `r` counts for query `q` when one is a
/// prefix of the other; related weights are summed per result (frequency x recency) and
/// squashed into 0..<1 with s / (s + 1). Queries are normalized like fuzzy patterns and
/// trimmed; an empty query is never recorded and has no boosts.
public actor InMemoryUsageStore: UsageStore {
    private struct Entry {
        var weight: Double
        var lastUsed: Date
    }

    /// Normalized query → result id → aggregate.
    private var entries: [String: [String: Entry]] = [:]

    public init() {}

    /// Number of stored (query, result) aggregates.
    var entryCount: Int { entries.values.reduce(0) { $0 + $1.count } }

    public func record(query: String, resultID: String, at date: Date) {
        let key = UsageMath.key(query)
        guard !key.isEmpty else { return }
        var entry = entries[key]?[resultID] ?? Entry(weight: 0, lastUsed: date)
        entry.weight = entry.weight * UsageMath.decay(from: entry.lastUsed, to: date) + 1
        entry.lastUsed = max(entry.lastUsed, date)
        entries[key, default: [:]][resultID] = entry
    }

    public func boosts(forQuery query: String, now: Date) -> [String: Double] {
        let key = UsageMath.key(query)
        guard !key.isEmpty else { return [:] }
        var sums: [String: Double] = [:]
        for (recorded, results) in entries where key.hasPrefix(recorded) || recorded.hasPrefix(key) {
            for (resultID, entry) in results {
                sums[resultID, default: 0] += entry.weight * UsageMath.decay(from: entry.lastUsed, to: now)
            }
        }
        return sums.mapValues { $0 / ($0 + 1) }
    }
}

/// The rules every `UsageStore` implementation shares, so the stores cannot drift apart.
enum UsageMath {
    /// A weight halves after this long without a new choice.
    static let halfLife: TimeInterval = 14 * 86_400

    /// The form in which a query is stored and compared.
    static func key(_ query: String) -> String {
        FuzzyMatcher.normalize(query).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decay(from start: Date, to end: Date) -> Double {
        pow(2, -max(0, end.timeIntervalSince(start)) / halfLife)
    }
}
