import Foundation

/// Decides which paths the file search may show, from `FileSearchSettings`.
///
/// Names are compared in one Unicode form (NFC) and regardless of case, so a path that the
/// file system or Spotlight hands over decomposed (NFD) matches a folder or pattern typed
/// composed. Diacritics count: "Pobrane" and "Pobrané" are different names.
///
/// Folder entries are expanded: `~` is the home directory and `~/x` a folder in it. Entries
/// that are not absolute paths after that (`Dev`, `~user`) are ignored. `.` and `..`
/// components are resolved textually; symbolic links are not followed.
public struct FileFilter: Sendable {
    /// The searched folders as full paths (composed, case as typed): no repeats, and none
    /// that lies inside another one from the list. Empty when no entry was an absolute path.
    public let searchFolders: [String]

    private let searchKeys: [[String]]
    private let excludedKeys: [[String]]
    private let patterns: [[Character]]
    private let showHidden: Bool

    public init(settings: FileSearchSettings, homeDirectory: String) {
        let home = homeDirectory.hasPrefix("/") ? Self.components(of: homeDirectory) : nil

        var folders: [[String]] = []
        for entry in settings.includeFolders {
            guard let folder = Self.expand(entry, home: home) else { continue }
            folders.append(folder)
        }
        let keys = folders.map { $0.map(Self.key) }
        var kept: [(path: [String], key: [String])] = []
        for (index, key) in keys.enumerated() {
            let covered = keys.enumerated().contains { other in
                guard Self.isPrefix(other.element, of: key) else { return false }
                // Inside another folder, or the same folder listed earlier.
                return other.element.count < key.count || other.offset < index
            }
            if !covered { kept.append((folders[index], key)) }
        }
        searchFolders = kept.map { "/" + $0.path.joined(separator: "/") }
        searchKeys = kept.map(\.key)
        excludedKeys = settings.excludeFolders.compactMap { Self.expand($0, home: home)?.map(Self.key) }
        patterns = settings.excludePatterns.map { Array(Self.key($0)) }
        showHidden = settings.showHidden
    }

    /// True when `path` (absolute) lies in a searched folder (or is one) and nothing below
    /// that folder leaves it out: an excluded folder at or below the searched one (one that
    /// contains the searched folder is ignored, so a folder chosen explicitly stays
    /// searchable), a component matching a pattern, or a hidden component.
    public func allows(_ path: String) -> Bool {
        guard path.hasPrefix("/") else { return false }
        let key = Self.components(of: path).map(Self.key)
        guard let folder = searchKeys.first(where: { Self.isPrefix($0, of: key) }) else { return false }
        for excluded in excludedKeys
        where excluded.count >= folder.count && Self.isPrefix(folder, of: excluded) && Self.isPrefix(excluded, of: key) {
            return false
        }
        for component in key.dropFirst(folder.count) {
            if !showHidden, component.hasPrefix(".") { return false }
            let characters = Array(component)
            if patterns.contains(where: { Self.matches($0[...], characters[...]) }) { return false }
        }
        return true
    }

    /// True when `folder` (a folder entry: absolute, `~` or `~/x`) is `allowed` (an entry too) or lies inside it,
    /// comparing names as `allows(_:)` does. False when either is not a path.
    public static func isCovered(_ folder: String, by allowed: String, homeDirectory: String) -> Bool {
        let home = homeDirectory.hasPrefix("/") ? components(of: homeDirectory) : nil
        guard let inner = expand(folder, home: home), let outer = expand(allowed, home: home) else { return false }
        return isPrefix(outer.map(key), of: inner.map(key))
    }

    /// Absolute path components of a folder entry, or nil when it is not an absolute path
    /// (also a `~` entry when the home directory is not one).
    private static func expand(_ entry: String, home: [String]?) -> [String]? {
        if entry == "~" { return home }
        if entry.hasPrefix("~/") { return home.map { $0 + components(of: String(entry.dropFirst(2))) } }
        guard entry.hasPrefix("/") else { return nil }
        return components(of: entry)
    }

    /// Components in NFC, case kept; empty and `.` components dropped, `..` resolved.
    private static func components(of path: String) -> [String] {
        var result: [String] = []
        for part in path.precomposedStringWithCanonicalMapping.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": _ = result.popLast()
            default: result.append(String(part))
            }
        }
        return result
    }

    /// The form names are compared in: NFC, case folded.
    private static func key(_ name: String) -> String {
        name.folding(options: .caseInsensitive, locale: nil).precomposedStringWithCanonicalMapping
    }

    private static func isPrefix(_ prefix: [String], of path: [String]) -> Bool {
        prefix.count <= path.count && zip(prefix, path).allSatisfy { $0.utf8.elementsEqual($1.utf8) }
    }

    /// `*` matches any run of characters (also none), `?` exactly one; the rest literally.
    private static func matches(_ pattern: ArraySlice<Character>, _ name: ArraySlice<Character>) -> Bool {
        var p = pattern.startIndex, n = name.startIndex
        var star: (pattern: Int, name: Int)?
        while n < name.endIndex {
            if p < pattern.endIndex, pattern[p] == "*" {
                star = (p, n); p += 1
            } else if p < pattern.endIndex, pattern[p] == "?" || pattern[p] == name[n] {
                p += 1; n += 1
            } else if let last = star {
                p = last.pattern + 1; n = last.name + 1; star = (last.pattern, last.name + 1)
            } else {
                return false
            }
        }
        while p < pattern.endIndex, pattern[p] == "*" { p += 1 }
        return p == pattern.endIndex
    }
}
