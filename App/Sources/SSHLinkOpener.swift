import AppKit

/// Opens a login's `ssh://` website in the app chosen in Settings › Developer, or in macOS's default for `ssh://` when
/// none is chosen or the chosen one is gone. Every other link opens as before.
enum SSHLinkOpener {
    struct App: Identifiable, Hashable {
        let id: String // bundle identifier
        let name: String
    }

    private static let probe = URL(string: "ssh://localhost")!

    /// Terminals that don't open `ssh://` links. A sandboxed app can't pass them launch arguments (macOS drops them), so
    /// they get a one-off `.command` script running `ssh [-p port] [user@]host`, which both open in a new window.
    private static let scriptTerminals = ["com.mitchellh.ghostty", "com.github.wez.wezterm"]
    /// Opens a script only once it's running: a script it's launched with is dropped.
    private static let launchFirst: Set<String> = ["com.github.wez.wezterm"]

    private static func linkHandlers() -> [URL] { NSWorkspace.shared.urlsForApplications(toOpen: probe) }

    /// The apps that open `ssh://` links, plus the installed terminals above, by name.
    static func apps() -> [App] {
        var seen = Set<String>()
        let terminals = scriptTerminals.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        return (linkHandlers() + terminals).compactMap { url -> App? in
            guard let id = Bundle(url: url)?.bundleIdentifier, seen.insert(id).inserted else { return nil }
            return App(id: id, name: name(of: url))
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The app macOS opens `ssh://` links in, e.g. "Terminal". Nil when none does.
    static func defaultAppName() -> String? {
        NSWorkspace.shared.urlForApplication(toOpen: probe).map(name(of:))
    }

    @MainActor static func open(_ url: URL) {
        guard url.scheme?.lowercased() == "ssh",
              let id = UserDefaults.standard.string(forKey: Pref.sshApp), !id.isEmpty,
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            NSWorkspace.shared.open(url)
            return
        }
        if !linkHandlers().contains(where: { Bundle(url: $0)?.bundleIdentifier == id }), scriptTerminals.contains(id),
           let command = SSHCommand.arguments(url) {
            run(command, in: app, id: id)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    @MainActor private static func run(_ command: [String], in app: URL, id: String) {
        let folder = FileManager.default.temporaryDirectory
        // Left behind when a terminal never ran its script.
        for old in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        where old.lastPathComponent.hasPrefix("ssh-") && old.pathExtension == "command"
            && ((try? old.resourceValues(forKeys: [.creationDateKey]).creationDate).flatMap { $0 } ?? .distantPast) < .now.addingTimeInterval(-60) {
            try? FileManager.default.removeItem(at: old)
        }
        let script = folder.appendingPathComponent("ssh-\(UUID().uuidString).command")
        guard FileManager.default.createFile(atPath: script.path, contents: Data(SSHCommand.script(command).utf8),
                                             attributes: [.posixPermissions: 0o700]) else {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        guard launchFirst.contains(id), NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty else {
            NSWorkspace.shared.open([script], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        Task { @MainActor in
            _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            try? await Task.sleep(for: .seconds(1.5))
            _ = try? await NSWorkspace.shared.open([script], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private static func name(of app: URL) -> String {
        let name = FileManager.default.displayName(atPath: app.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
