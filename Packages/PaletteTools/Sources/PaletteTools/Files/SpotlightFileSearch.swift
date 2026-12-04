import CoreServices
import Foundation
import Synchronization

/// Finds files and folders by name in the Spotlight index (`MDQuery`), read only.
///
/// Each search is one synchronous query on a background dispatch queue, never on the Swift
/// concurrency pool: it blocks its thread until Spotlight has gathered the results. It is
/// stopped when the calling task is cancelled and after `timeout`; the results are read even
/// then, but a synchronous query stopped while gathering has so far always had none. No index
/// or a failed query gives no results; nothing is logged, so no path or name can reach a log.
public struct SpotlightFileSearch: FileSearching {
    public init() {}

    /// A query still gathering after this long is stopped.
    static let timeout = DispatchTimeInterval.seconds(2)

    /// The Spotlight query for items whose name has `pattern`'s fragments in order, from the
    /// start of the name unless `anywhere` (`rap*mies*`, `*ortmies*`), regardless of case
    /// (`c`) and diacritics (`d`). Characters with a meaning inside the quoted value (`\`,
    /// `"`, `*`, `?`) are escaped with `\` in every fragment, so they are matched literally.
    /// `kind` adds a condition on `public.folder`, which plain folders have in their type tree
    /// and packages (applications, bundles) do not: `.folders` keeps only plain folders,
    /// `.files` everything else.
    static func queryString(for pattern: NamePattern, kind: FileKind = .any) -> String {
        func escaped(_ fragment: String) -> String {
            var result = ""
            for character in fragment {
                if "\\\"*?".contains(character) { result.append("\\") }
                result.append(character)
            }
            return result
        }
        let wildcard = (pattern.anywhere ? "*" : "") + pattern.fragments.map(escaped).joined(separator: "*") + "*"
        let name = "kMDItemFSName == \"\(wildcard)\"cd"
        switch kind {
        case .any: return name
        case .files: return name + " && kMDItemContentTypeTree != \"public.folder\""
        case .folders: return name + " && kMDItemContentTypeTree == \"public.folder\""
        }
    }

    public func files(matching pattern: NamePattern, in folders: [String], limit: Int, kind: FileKind) async -> [FileHit] {
        guard !pattern.isEmpty, !folders.isEmpty, limit > 0, !Task.isCancelled else { return [] }
        let run = QueryRun()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(
                        returning: run.execute(pattern: pattern, folders: folders, limit: limit, kind: kind))
                }
            }
        } onCancel: {
            run.stop()
        }
    }
}

/// One query from creation to release, stoppable from any thread.
private final class QueryRun: Sendable {
    private struct State: @unchecked Sendable {
        /// The query while it runs; nil before it starts and once it is done.
        var query: MDQuery?
        /// Set by `stop()`; a query not started yet then never starts.
        var stopped = false
    }

    // MDQuery is a Core Foundation object: it is only touched under this lock or by the
    // thread that runs it.
    private let state = Mutex(State())

    /// Stops the query if it is running, and keeps one from starting. Any thread.
    func stop() {
        state.withLock { state in
            state.stopped = true
            if let query = state.query { MDQueryStop(query) }
        }
    }

    /// Runs the query on the calling thread, which it blocks until Spotlight is done gathering,
    /// the query is stopped, or `SpotlightFileSearch.timeout` has passed.
    func execute(pattern: NamePattern, folders: [String], limit: Int, kind: FileKind) -> [FileHit] {
        let attributes = [kMDItemPath, kMDItemContentTypeTree] as CFArray
        guard let query = MDQueryCreate(
            kCFAllocatorDefault, SpotlightFileSearch.queryString(for: pattern, kind: kind) as CFString, attributes, nil)
        else { return [] }
        MDQuerySetSearchScope(query, folders as CFArray, 0)
        MDQuerySetMaxCount(query, limit)

        let started = state.withLock { state in
            guard !state.stopped else { return false }
            state.query = query
            return true
        }
        guard started else { return [] }
        // Released in every path: the lock no longer holds the query once this returns.
        defer { state.withLock { $0.query = nil } }

        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + SpotlightFileSearch.timeout) {
            [weak self] in self?.stop()
        }
        // False both for a failed query and for one stopped while gathering; a failed one has
        // no results, a stopped one keeps what it gathered, so the answer is not checked.
        _ = MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
        // A late `stop()` (timeout, cancel) must not reach the query while its results are read.
        state.withLock { $0.query = nil }
        MDQueryDisableUpdates(query)

        var hits: [FileHit] = []
        let count = min(max(MDQueryGetResultCount(query), 0), limit)
        hits.reserveCapacity(count)
        for index in 0..<count {
            guard let raw = MDQueryGetResultAtIndex(query, index) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { continue }
            let types = MDItemCopyAttribute(item, kMDItemContentTypeTree) as? [String] ?? []
            // Packages (applications, bundles) are folders on disk but files to the user.
            hits.append(FileHit(path: path, isDirectory: types.contains("public.folder")))
        }
        return hits
    }
}
