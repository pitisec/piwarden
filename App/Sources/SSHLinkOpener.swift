import AppKit

/// Opens a login's `ssh://` website in the app chosen in Settings › Developer, or in macOS's default for `ssh://` when
/// none is chosen or the chosen one is gone. Every other link opens as before.
enum SSHLinkOpener {
    struct App: Identifiable, Hashable {
        let id: String // bundle identifier
        let name: String
    }

    private static let probe = URL(string: "ssh://localhost")!

    /// The apps that say they open `ssh://` links, by name.
    static func apps() -> [App] {
        var seen = Set<String>()
        return NSWorkspace.shared.urlsForApplications(toOpen: probe).compactMap { url -> App? in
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
        if url.scheme?.lowercased() == "ssh",
           let id = UserDefaults.standard.string(forKey: Pref.sshApp), !id.isEmpty,
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        NSWorkspace.shared.open(url)
    }

    private static func name(of app: URL) -> String {
        let name = FileManager.default.displayName(atPath: app.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
