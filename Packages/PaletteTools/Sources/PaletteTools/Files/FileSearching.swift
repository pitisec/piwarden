/// One file or folder found by a `FileSearching` search.
public struct FileHit: Sendable, Equatable {
    /// Absolute path.
    public let path: String
    public let isDirectory: Bool

    public init(path: String, isDirectory: Bool) {
        self.path = path
        self.isDirectory = isDirectory
    }
}

/// Which items a search keeps: both, only files (packages such as applications count as files),
/// or only plain folders.
public enum FileKind: Sendable, Equatable {
    case any, files, folders

    /// Whether a hit of this shape is kept.
    public func allows(_ hit: FileHit) -> Bool {
        switch self {
        case .any: true
        case .files: !hit.isDirectory
        case .folders: hit.isDirectory
        }
    }
}

/// Finds files and folders by name; `SpotlightFileSearch` does it with Spotlight.
public protocol FileSearching: Sendable {
    /// At most `limit` items inside `folders` (absolute paths) whose name matches `pattern`,
    /// regardless of case and diacritics. When the calling task is cancelled it returns
    /// quickly with what it has found so far. Only items of `kind` count, so `limit` is spent
    /// on them.
    func files(matching pattern: NamePattern, in folders: [String], limit: Int, kind: FileKind) async -> [FileHit]
}

/// Opens files and shows them in Finder. The app implements it with `NSWorkspace`.
public protocol FileOpening: Sendable {
    /// false when the file could not be opened (for example, it is gone).
    @MainActor func open(fileAt path: String) async -> Bool
    @MainActor func revealInFinder(path: String)
}
