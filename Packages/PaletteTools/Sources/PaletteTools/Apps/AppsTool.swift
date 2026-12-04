import Foundation
import Synchronization

/// Installed applications, matched by their display name and their alternate names, for text typed in Tools
/// without a prefix. Return opens the app, Option-Return shows it in Finder. Picks are remembered per query
/// and lift the app for that query and the ones it starts or continues. From nextsol's `AppsProvider`.
///
/// The index is built by `reload()` and swapped in whole; `results(for:)` only reads it, so a search never
/// touches the disk. Only the very first query waits for a scan, when `toolsDidOpen()` has not started one yet.
public final class AppsTool: PaletteTool {
    public let id = "apps"
    public let prefixes: [String] = []
    public let answersWithoutPrefix = true
    public let symbol = "square.grid.2x2"
    public var name: String { String(localized: "Applications", bundle: .module) }
    public var summary: String { String(localized: "Open installed apps by name", bundle: .module) }

    private let opener: any AppOpening
    private let usage: any UsageStore
    private let maxResults: Int
    private let homeDirectory: String
    private let watchedPaths: [String]
    private let now: @Sendable () -> Date
    private let scan: @Sendable () -> [AppEntry]
    private let state = Mutex(State())
    /// Set by the first `toolsDidOpen()`; kept so it watches as long as the tool lives.
    private let watcher = Mutex<(started: Bool, watcher: DirectoryWatcher?)>((false, nil))

    /// - Parameters:
    ///   - usage: Remembers which app was picked for which query.
    ///   - homeDirectory: Shown as "~" in subtitles.
    ///   - watchedPaths: Directories whose changes trigger a new scan, watched from the first `toolsDidOpen()`.
    ///   - scan: Lists the installed applications. Synchronous and free to touch the disk:
    ///     it is never called on the caller's thread.
    public init(
        opener: any AppOpening,
        usage: any UsageStore,
        maxResults: Int = 8,
        homeDirectory: String = RealHome.path,
        watchedPaths: [String] = [],
        now: @escaping @Sendable () -> Date = Date.init,
        scan: @escaping @Sendable () -> [AppEntry]
    ) {
        var home = homeDirectory
        while home.count > 1, home.hasSuffix("/") { home.removeLast() }
        self.opener = opener
        self.usage = usage
        self.maxResults = maxResults
        self.homeDirectory = home
        self.watchedPaths = watchedPaths
        self.now = now
        self.scan = scan
    }

    /// Number of applications in the index; 0 before the first `reload()` has finished.
    public var appCount: Int { state.withLock { $0.index?.count ?? 0 } }

    /// Reloads waiting for the scan after the running one.
    var queuedReloadCount: Int { state.withLock { $0.queued.count } }

    /// The first call scans in the background and starts watching `watchedPaths`; later calls do nothing.
    public func toolsDidOpen() {
        let first = watcher.withLock { state in
            guard !state.started else { return false }
            state.started = true
            return true
        }
        guard first else { return }
        Task.detached { await self.reload() }
        guard !watchedPaths.isEmpty else { return }
        let directoryWatcher = DirectoryWatcher(paths: watchedPaths) { [weak self] in
            guard let self else { return }
            Task.detached { await self.reload() }
        }
        watcher.withLock { $0.watcher = directoryWatcher }
        directoryWatcher.start()
    }

    /// Runs `scan` off the caller's thread and swaps the index in atomically.
    ///
    /// Concurrent calls coalesce: at most one scan runs at a time, and the calls made while
    /// it runs share one more scan after it. Every call returns once a scan that started
    /// after the call has been indexed.
    public func reload() async {
        await withCheckedContinuation { continuation in
            let startsScanning = state.withLock { state in
                if state.isScanning {
                    state.queued.append(continuation)
                    return false
                }
                state.isScanning = true
                state.current = [continuation]
                return true
            }
            if startsScanning {
                // A scan blocks on file I/O: keep it off the cooperative thread pool.
                DispatchQueue.global(qos: .userInitiated).async { self.runScans() }
            }
        }
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let title = String(localized: "Applications", bundle: .module)
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.prefix == nil, !FuzzyMatcher.Pattern(text).isEmpty, maxResults > 0 else {
            return ToolSection(title: title, rows: [])
        }
        if state.withLock({ $0.index == nil }) { await reload() }
        let boosts = await usage.boosts(forQuery: text, now: now())
        return ToolSection(title: title, rows: ranked(for: text, boosts: boosts).map { row(for: $0, query: text) })
    }

    // MARK: - Ranking

    /// One match: its score from the names and its rank, the score lifted by the usage boost.
    struct Ranked {
        let path: String
        let name: String
        let subtitle: String
        let score: Double
        let rank: Double
    }

    /// The best `maxResults` matches for `text`, best first: by `score + 0.5 * boost` (the boost clamped to
    /// 0...1), then by name, then by path. Empty before the first scan.
    func ranked(for text: String, boosts: [String: Double]) -> [Ranked] {
        let pattern = FuzzyMatcher.Pattern(text)
        guard !pattern.isEmpty, maxResults > 0, let index = state.withLock({ $0.index }) else { return [] }
        var matches: [Ranked] = []
        for app in index {
            guard let score = app.score(pattern) else { continue }
            let boost = boosts[app.path] ?? 0
            let rank = score + 0.5 * (boost.isNaN ? 0 : min(max(boost, 0), 1))
            matches.append(Ranked(path: app.path, name: app.name, subtitle: app.subtitle, score: score, rank: rank))
        }
        matches.sort { a, b in
            if a.rank != b.rank { return a.rank > b.rank }
            return (a.name, a.path) < (b.name, b.path)
        }
        return Array(matches.prefix(maxResults))
    }

    // MARK: - Index

    /// One application, prepared for matching and display.
    private struct IndexedApp: Sendable {
        let path: String
        let name: String
        let subtitle: String
        let nameCandidate: FuzzyMatcher.Candidate
        let alternateCandidates: [FuzzyMatcher.Candidate]

        /// The best score among the names; a match through an alternate name counts for less,
        /// so the name on screen wins a tie.
        func score(_ pattern: FuzzyMatcher.Pattern) -> Double? {
            var best = FuzzyMatcher.score(pattern, in: nameCandidate)
            for candidate in alternateCandidates {
                guard let score = FuzzyMatcher.score(pattern, in: candidate) else { continue }
                let weighted = score * AppsTool.alternateNameWeight
                if best.map({ weighted > $0 }) ?? true { best = weighted }
            }
            return best
        }
    }

    private struct State {
        /// nil until the first scan has finished.
        var index: [IndexedApp]?
        var isScanning = false
        /// Reloads waiting for the running scan.
        var current: [CheckedContinuation<Void, Never>] = []
        /// Reloads that arrived during the running scan and wait for the next one.
        var queued: [CheckedContinuation<Void, Never>] = []
    }

    static let alternateNameWeight = 0.9

    /// Scans until no reload is waiting for a newer scan. Blocking.
    private func runScans() {
        while true {
            let index = scan().map { indexed($0) }
            let (finished, scansAgain) = state.withLock { state in
                state.index = index
                let finished = state.current
                state.current = state.queued
                state.queued = []
                state.isScanning = !state.current.isEmpty
                return (finished, state.isScanning)
            }
            for continuation in finished { continuation.resume() }
            if !scansAgain { return }
        }
    }

    private func indexed(_ entry: AppEntry) -> IndexedApp {
        IndexedApp(
            path: entry.path,
            name: entry.name,
            subtitle: subtitle(forAppAt: entry.path),
            nameCandidate: FuzzyMatcher.Candidate(entry.name),
            alternateCandidates: entry.alternateNames.map { FuzzyMatcher.Candidate($0) })
    }

    /// The directory holding the bundle, with the home directory shortened to "~".
    private func subtitle(forAppAt path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        let parent = slash == path.startIndex ? "/" : String(path[..<slash])
        if parent == homeDirectory { return "~" }
        if homeDirectory != "/", parent.hasPrefix(homeDirectory + "/") {
            return "~" + parent.dropFirst(homeDirectory.count)
        }
        return parent
    }

    // MARK: - Rows

    /// Return remembers the pick and opens the app; Option-Return shows it in Finder.
    private func row(for match: Ranked, query: String) -> ToolResult {
        let path = match.path
        let opener = opener
        let reveal = ToolAction(title: String(localized: "Show in Finder", bundle: .module)) {
            opener.revealInFinder(path: path)
            return .dismiss(flash: nil)
        }
        return ToolResult(
            id: path, title: match.name, subtitle: match.subtitle, symbol: "app", filePath: path,
            returnTitle: String(localized: "Open", bundle: .module), alternate: reveal
        ) { [self] in
            await usage.record(query: query, resultID: path, at: now())
            if await !opener.open(appAt: path) {
                // Most likely the application is gone: refresh the index, without
                // making the palette wait for the scan.
                Task.detached { await self.reload() }
            }
            return .dismiss(flash: nil)
        }
    }
}
