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
    /// The URLs whose access was started, by path: only these can stop it again.
    private static var started: [String: URL] = [:]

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

    /// Whether the folder, or a folder holding it, is allowed.
    static func hasAccess(_ folder: String) -> Bool {
        let path = expand(folder)
        return allowedPaths.contains { path == $0 || path.hasPrefix($0.hasSuffix("/") ? $0 : $0 + "/") }
    }

    /// At launch: takes back the access the bookmarks keep (once per launch; it lasts until the app quits). A folder
    /// that can't be reached now (a disk not plugged in) keeps its bookmark for the next launch; only Remove drops one.
    static func restore() {
        var paths: [String] = []
        var stored = bookmarks
        for (path, data) in stored where started[path] == nil {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale),
                  url.startAccessingSecurityScopedResource() else { continue }
            if stale, let fresh = try? url.bookmarkData(options: .withSecurityScope) { stored[path] = fresh }
            started[path] = url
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
        // The picker needs the app in front; a menu-bar-only app goes back to that afterwards.
        let policy = NSApp.activationPolicy()
        if policy != .regular { NSApp.setActivationPolicy(.regular) }
        defer { if policy != .regular { NSApp.setActivationPolicy(policy) } }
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
        if let old = started.updateValue(url, forKey: path) { old.stopAccessingSecurityScopedResource() }
        var stored = bookmarks
        stored[path] = data
        bookmarks = stored
        allowed.withLock { if !$0.contains(path) { $0.append(path) } }
        let written = written(path)
        var list = folders
        let listed = list.contains { expand($0) == path }
        if let folder, expand(folder) != path, let i = list.firstIndex(of: folder) {
            // Another folder was picked: it takes this one's place, unless it's on the list already.
            if listed { list.remove(at: i) } else { list[i] = written }
        } else if !listed {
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
        started.removeValue(forKey: path)?.stopAccessingSecurityScopedResource()
    }

    /// A path as the list shows it: under the home folder with `~`.
    private static func written(_ path: String) -> String {
        let home = RealHome.path
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + path.dropFirst(home.count) }
        return path
    }
}
