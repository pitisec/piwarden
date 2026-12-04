import AppKit
import PaletteTools
import Synchronization

/// The folders the palette's file search looks in (Settings › Tools), and the access the sandbox needs for each: the
/// user allows a folder once in the system's folder picker and a security-scoped bookmark keeps that access across
/// launches. A folder without access is not searched.
@MainActor
enum FileSearchAccess {
    /// [String]: folders as written (`~`, `~/Code`, `/Volumes/Data`); no value: `~`.
    nonisolated static let foldersKey = "paletteFileFolders"
    /// [String: Data]: a bookmark per folder (by expanded path).
    static let bookmarksKey = "paletteFileBookmarks"
    /// Bool: the first use of Tools has asked for access already; it never asks by itself again.
    static let askedKey = "paletteFileAccessAsked"

    /// The expanded paths with access now, for the search off the main thread.
    private nonisolated static let allowed = Mutex<[String]>([])

    nonisolated static var allowedPaths: [String] { allowed.withLock { $0 } }

    static var folders: [String] {
        get { UserDefaults.standard.stringArray(forKey: foldersKey) ?? FileSearchSettings.defaultIncludeFolders }
        set { UserDefaults.standard.set(newValue, forKey: foldersKey) }
    }

    /// The search settings: these folders, nextsol's exclusions.
    nonisolated static var settings: FileSearchSettings {
        FileSearchSettings(includeFolders: UserDefaults.standard.stringArray(forKey: foldersKey) ?? FileSearchSettings.defaultIncludeFolders)
    }

    private static var bookmarks: [String: Data] {
        get { (UserDefaults.standard.dictionary(forKey: bookmarksKey) as? [String: Data]) ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: bookmarksKey) }
    }

    /// `~` and `~/x` from the real home folder (the sandbox's own home is its container).
    static func expand(_ folder: String) -> String {
        if folder == "~" { return RealHome.path }
        if folder.hasPrefix("~/") { return RealHome.path + folder.dropFirst(1) }
        return folder
    }

    static func hasAccess(_ folder: String) -> Bool { allowedPaths.contains(expand(folder)) }

    /// At launch: takes back the access the bookmarks keep (once per launch; it lasts until the app quits).
    static func restore() {
        var paths: [String] = []
        var stored = bookmarks
        for (path, data) in stored {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale),
                  url.startAccessingSecurityScopedResource() else { stored[path] = nil; continue }
            if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope) { stored[path] = fresh }
            paths.append(path)
        }
        bookmarks = stored
        allowed.withLock { $0 = paths }
    }

    /// The first use of Tools asks for the folders without access, once ever.
    static var needsFirstAsk: Bool {
        !UserDefaults.standard.bool(forKey: askedKey) && folders.contains { !hasAccess($0) }
    }

    static func markAsked() { UserDefaults.standard.set(true, forKey: askedKey) }

    /// The system's folder picker, opened at `folder`; picking it (or another folder, which then takes its place in
    /// the list) keeps access to it. False when cancelled.
    @discardableResult
    static func ask(for folder: String?) -> Bool {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Allow")
        panel.message = String(localized: "piWarden searches files here only from the command palette's Tools.")
        panel.directoryURL = URL(fileURLWithPath: expand(folder ?? "~"), isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? url.bookmarkData(options: .withSecurityScope),
              url.startAccessingSecurityScopedResource() else { return false }
        let path = url.standardizedFileURL.path
        var stored = bookmarks
        stored[path] = data
        bookmarks = stored
        allowed.withLock { if !$0.contains(path) { $0.append(path) } }
        let written = written(path)
        var list = folders
        if let folder, expand(folder) != path, let i = list.firstIndex(of: folder) {
            list[i] = written
        } else if !list.contains(where: { expand($0) == path }) {
            list.append(written)
        }
        folders = list
        return true
    }

    /// Takes a folder off the list, with its access.
    static func remove(_ folder: String) {
        let path = expand(folder)
        folders = folders.filter { $0 != folder }
        var stored = bookmarks
        stored[path] = nil
        bookmarks = stored
        allowed.withLock { $0.removeAll { $0 == path } }
        URL(fileURLWithPath: path).stopAccessingSecurityScopedResource()
    }

    /// A path as the list shows it: under the home folder with `~`.
    private static func written(_ path: String) -> String {
        let home = RealHome.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}
