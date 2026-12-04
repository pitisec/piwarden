import Foundation

/// Durable `UsageStore` with the semantics of `InMemoryUsageStore` (the same `UsageMath`), kept as one
/// JSON file. The file is read on first use; a missing or unreadable one counts as empty. Every `record`
/// writes the whole file again, atomically, without the entries whose weight has decayed below 0.01.
/// A failed write is ignored: the choices stay in memory for this run.
public actor JSONUsageStore: UsageStore {
    private struct Entry: Codable {
        var weight: Double
        var lastUsed: Date
    }

    private struct Contents: Codable {
        var version = 1
        /// Normalized query → result id → aggregate.
        var entries: [String: [String: Entry]]
    }

    private static let pruneThreshold = 0.01

    private let fileURL: URL
    /// nil until the file has been read.
    private var loaded: [String: [String: Entry]]?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Number of stored (query, result) aggregates.
    var entryCount: Int { entries().values.reduce(0) { $0 + $1.count } }

    public func record(query: String, resultID: String, at date: Date) {
        let key = UsageMath.key(query)
        guard !key.isEmpty else { return }
        var all = entries()
        var entry = all[key]?[resultID] ?? Entry(weight: 0, lastUsed: date)
        entry.weight = entry.weight * UsageMath.decay(from: entry.lastUsed, to: date) + 1
        entry.lastUsed = max(entry.lastUsed, date)
        all[key, default: [:]][resultID] = entry
        loaded = Self.pruned(all, now: date)
        save()
    }

    public func boosts(forQuery query: String, now: Date) -> [String: Double] {
        let key = UsageMath.key(query)
        guard !key.isEmpty else { return [:] }
        var sums: [String: Double] = [:]
        for (recorded, results) in entries() where key.hasPrefix(recorded) || recorded.hasPrefix(key) {
            for (resultID, entry) in results {
                sums[resultID, default: 0] += entry.weight * UsageMath.decay(from: entry.lastUsed, to: now)
            }
        }
        return sums.mapValues { $0 / ($0 + 1) }
    }

    /// The entries, read from the file the first time.
    private func entries() -> [String: [String: Entry]] {
        if let loaded { return loaded }
        let read = (try? Data(contentsOf: fileURL))
            .flatMap { try? JSONDecoder().decode(Contents.self, from: $0) }?.entries ?? [:]
        loaded = read
        return read
    }

    /// Without the entries whose decayed weight at `now` is below the threshold, and the queries left empty.
    private static func pruned(_ entries: [String: [String: Entry]], now: Date) -> [String: [String: Entry]] {
        entries.compactMapValues { results in
            let kept = results.filter { $0.value.weight * UsageMath.decay(from: $0.value.lastUsed, to: now) >= pruneThreshold }
            return kept.isEmpty ? nil : kept
        }
    }

    private func save() {
        guard let loaded, let data = try? JSONEncoder().encode(Contents(entries: loaded)) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
