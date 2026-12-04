import Foundation

/// User preferences of the file search: where to look and what to leave out.
///
/// Folders are written as the user sees them: absolute (`/Volumes/Dane`) or from the home
/// directory (`~`, `~/Dev`). `FileFilter` turns them into real paths.
public struct FileSearchSettings: Codable, Sendable, Equatable {
    /// Folders searched, with everything inside them.
    public var includeFolders: [String]
    /// Folders left out, with everything inside them.
    public var excludeFolders: [String]
    /// Name patterns (`*` = any run of characters, `?` = one character) matched against every
    /// path component below a searched folder; a match leaves out that item and its contents.
    public var excludePatterns: [String]
    /// Whether names starting with "." below a searched folder are shown.
    public var showHidden: Bool

    /// Each list keeps at most this many entries.
    public static let maxListLength = 100

    public static let defaultIncludeFolders = ["~"]
    public static let defaultExcludeFolders = ["~/Library"]
    public static let defaultExcludePatterns = [
        "node_modules", ".git", ".build", "DerivedData", "Pods", "build", "*.log", "*.tmp", ".DS_Store",
    ]

    public static let `default` = FileSearchSettings()

    public init(
        includeFolders: [String] = FileSearchSettings.defaultIncludeFolders,
        excludeFolders: [String] = FileSearchSettings.defaultExcludeFolders,
        excludePatterns: [String] = FileSearchSettings.defaultExcludePatterns,
        showHidden: Bool = false
    ) {
        self.includeFolders = includeFolders
        self.excludeFolders = excludeFolders
        self.excludePatterns = excludePatterns
        self.showHidden = showHidden
    }

    private enum CodingKeys: String, CodingKey { case includeFolders, excludeFolders, excludePatterns, showHidden }

    /// Per field: a missing or undecodable value falls back to the default for that field only.
    /// Unknown keys (nextsol's `anywhereMarker`) are ignored. Values are not cleaned here; `sanitized()` does that.
    public init(from decoder: Decoder) throws {
        let defaults = FileSearchSettings()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        includeFolders = (try? container.decodeIfPresent([String].self, forKey: .includeFolders))
            ?? defaults.includeFolders
        excludeFolders = (try? container.decodeIfPresent([String].self, forKey: .excludeFolders))
            ?? defaults.excludeFolders
        excludePatterns = (try? container.decodeIfPresent([String].self, forKey: .excludePatterns))
            ?? defaults.excludePatterns
        showHidden = (try? container.decodeIfPresent(Bool.self, forKey: .showHidden)) ?? defaults.showHidden
    }

    /// Purely textual cleanup of every list: entries trimmed of white space and of trailing "/"
    /// (a lone "/" stays), empty and repeated ones dropped (the first occurrence keeps its
    /// place), at most `maxListLength` of them. An empty `includeFolders` becomes `["~"]`.
    /// Entries that are not paths (`Dev`, `~user`) are kept; `FileFilter` ignores them.
    public func sanitized() -> FileSearchSettings {
        let include = Self.cleaned(includeFolders)
        return FileSearchSettings(
            includeFolders: include.isEmpty ? Self.defaultIncludeFolders : include,
            excludeFolders: Self.cleaned(excludeFolders),
            excludePatterns: Self.cleaned(excludePatterns),
            showHidden: showHidden)
    }

    private static func cleaned(_ entries: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in entries {
            var trimmed = Substring(entry.trimmingCharacters(in: .whitespacesAndNewlines))
            while trimmed.count > 1, trimmed.hasSuffix("/") { trimmed.removeLast() }
            let value = String(trimmed)
            guard !value.isEmpty, seen.insert(value).inserted else { continue }
            result.append(value)
            if result.count == maxListLength { break }
        }
        return result
    }
}
