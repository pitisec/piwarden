import Foundation

/// Files and folders found by name in the folders chosen in `FileSearchSettings`, from nextsol's `FilesProvider`.
///
/// Without a prefix it adds a few rows (files and folders) once the text has `unprefixedMinLength`
/// characters, the whole text matched anywhere in the name. Behind `f` it lists more, from one
/// character, and only files (packages such as applications count as files); behind `d` only folders.
/// Hits are filtered by `FileFilter` and ranked by how well their name matches the text.
///
/// Only folders the app may read are searched: a folder from the settings counts when it is one of
/// `allowedFolders()` or lies inside one. With none of them, `f` and `d` show a row that asks for
/// access, and the list without a prefix shows nothing.
public final class FilesTool: PaletteTool {
    public let id = "files"
    public let prefixes = ["f", "d"]
    public let answersWithoutPrefix = true
    public let symbol = "doc.text.magnifyingglass"
    public var name: String { String(localized: "Files and Folders", bundle: .module) }
    public var summary: String { String(localized: "Find files with f and a space, folders with d", bundle: .module) }

    static let unprefixedLimit = 5
    static let unprefixedMinLength = 3
    static let prefixedLimit = 50
    static let prefixedMinLength = 1
    /// `FileSearching` is asked for this many times the rows wanted: the filter drops some hits.
    static let searchLimitFactor = 4
    /// The id of the row that asks for access.
    static let accessRowID = "access"

    private let search: any FileSearching
    private let opener: any FileOpening
    private let settings: @Sendable () -> FileSearchSettings
    private let allowedFolders: @Sendable () -> [String]
    private let homeDirectory: String
    private let debounce: Duration
    private let askAccess: (@MainActor @Sendable () -> Void)?

    /// - Parameters:
    ///   - settings: Read on every query, so changes apply to the next one.
    ///   - allowedFolders: The folders the app may read (absolute, or `~`-based), read on every query.
    ///   - homeDirectory: Expands "~" in the settings and is shown as "~" in subtitles.
    ///   - debounce: How long a query waits before searching; a query cancelled meanwhile
    ///     (the user kept typing) never reaches `search`.
    ///   - askAccess: What the access row runs (opens Settings › Tools); nil: the row only informs.
    public init(
        search: any FileSearching,
        opener: any FileOpening,
        settings: @escaping @Sendable () -> FileSearchSettings,
        allowedFolders: @escaping @Sendable () -> [String],
        homeDirectory: String = RealHome.path,
        debounce: Duration = .milliseconds(120),
        askAccess: (@MainActor @Sendable () -> Void)? = nil
    ) {
        var home = homeDirectory
        while home.count > 1, home.hasSuffix("/") { home.removeLast() }
        self.search = search
        self.opener = opener
        self.settings = settings
        self.allowedFolders = allowedFolders
        self.homeDirectory = home
        self.debounce = debounce
        self.askAccess = askAccess
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let filesTitle = String(localized: "Files", bundle: .module)
        let limit: Int
        let kind: FileKind
        let namePattern: NamePattern
        let fuzzyText: String
        let title: String
        switch query.prefix {
        case nil:
            guard query.text.count >= Self.unprefixedMinLength else { return ToolSection(title: filesTitle, rows: []) }
            limit = Self.unprefixedLimit
            kind = .any
            namePattern = .contains(query.text)
            fuzzyText = query.text
            title = filesTitle
        case "f", "d":
            let folders = query.prefix == "d"
            limit = Self.prefixedLimit
            kind = folders ? .folders : .files
            namePattern = .parse(query.text)
            fuzzyText = namePattern.fragments.joined()
            title = folders ? String(localized: "Folders", bundle: .module) : filesTitle
        default:
            return ToolSection(title: filesTitle, rows: [])
        }

        let filter = FileFilter(settings: settings(), homeDirectory: homeDirectory)
        guard !filter.searchFolders.isEmpty else { return ToolSection(title: title, rows: []) }
        let allowed = allowedFolders()
        let folders = filter.searchFolders.filter { folder in
            allowed.contains { FileFilter.isCovered(folder, by: $0, homeDirectory: homeDirectory) }
        }
        guard !folders.isEmpty else {
            return ToolSection(title: title, rows: query.prefix == nil ? [] : [accessRow()])
        }

        let pattern = FuzzyMatcher.Pattern(fuzzyText)
        guard !namePattern.isEmpty, fuzzyText.count >= Self.prefixedMinLength, !pattern.isEmpty else {
            return ToolSection(title: title, rows: [])
        }

        if debounce > .zero { try? await Task.sleep(for: debounce) }
        guard !Task.isCancelled else { return ToolSection(title: title, rows: []) }

        let hits = await search.files(
            matching: namePattern, in: folders, limit: limit * Self.searchLimitFactor, kind: kind)

        var matches: [(hit: FileHit, name: String, score: Double)] = []
        var seen = Set<String>()
        for hit in hits where kind.allows(hit) && filter.allows(hit.path) && seen.insert(hit.path).inserted {
            let name = Self.name(of: hit.path)
            guard let score = FuzzyMatcher.score(pattern, in: FuzzyMatcher.Candidate(name)) else { continue }
            matches.append((hit, name, score))
        }
        matches.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.hit.path.utf8.count != b.hit.path.utf8.count { return a.hit.path.utf8.count < b.hit.path.utf8.count }
            return a.hit.path < b.hit.path
        }
        return ToolSection(title: title, rows: matches.prefix(limit).map { row(for: $0.hit, name: $0.name) })
    }

    // MARK: - Rows

    /// The last path component (no file-system access, unlike `URL(fileURLWithPath:)`).
    static func name(of path: String) -> String {
        let trimmed = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        guard let slash = trimmed.lastIndex(of: "/") else { return trimmed }
        let name = trimmed[trimmed.index(after: slash)...]
        return name.isEmpty ? trimmed : String(name)
    }

    /// The folder holding the item, with the home directory shortened to "~".
    private func subtitle(forItemAt path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        let parent = slash == path.startIndex ? "/" : String(path[..<slash])
        if parent == homeDirectory { return "~" }
        if homeDirectory != "/", parent.hasPrefix(homeDirectory + "/") {
            return "~" + parent.dropFirst(homeDirectory.count)
        }
        return parent
    }

    /// Return opens the item (the palette stays open when it could not), Option-Return shows it in Finder.
    private func row(for hit: FileHit, name: String) -> ToolResult {
        let path = hit.path
        let opener = opener
        let reveal = ToolAction(title: String(localized: "Show in Finder", bundle: .module)) {
            opener.revealInFinder(path: path)
            return .dismiss(flash: nil)
        }
        return ToolResult(
            id: path, title: name, subtitle: subtitle(forItemAt: path), symbol: hit.isDirectory ? "folder" : "doc",
            filePath: path, returnTitle: String(localized: "Open", bundle: .module), alternate: reveal
        ) {
            await opener.open(fileAt: path) ? .dismiss(flash: nil) : .keepOpen
        }
    }

    /// No searched folder may be read yet: Return opens the place to allow it, when there is one.
    private func accessRow() -> ToolResult {
        var perform: (@MainActor @Sendable () async -> ToolOutcome)?
        if let askAccess {
            perform = { @MainActor @Sendable in
                askAccess()
                return .dismiss(flash: nil)
            }
        }
        return ToolResult(
            id: Self.accessRowID, title: String(localized: "Allow searching files in Settings › Tools", bundle: .module),
            symbol: "lock", perform: perform)
    }
}
