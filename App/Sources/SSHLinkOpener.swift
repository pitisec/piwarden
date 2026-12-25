import AppKit

/// Opens a login's `ssh://` website in the app chosen in Settings › Developer, or in macOS's default for `ssh://` when
/// none is chosen or the chosen one is gone. Every other link opens as before.
enum SSHLinkOpener {
    struct App: Identifiable, Hashable {
        let id: String // bundle identifier
        let name: String
    }

    private static let probe = URL(string: "ssh://localhost")!

    /// Terminals that don't open `ssh://` links but run a command given at launch: they get `ssh [-p port] [user@]host`.
    /// Each launch is a new instance, the way these apps document it (`open -na Ghostty.app --args -e …`).
    private static let commandTerminals = ["com.mitchellh.ghostty", "com.github.wez.wezterm", "org.alacritty", "net.kovidgoyal.kitty"]

    private static func launchArguments(_ id: String, running command: [String]) -> [String]? {
        switch id {
        case "com.mitchellh.ghostty", "org.alacritty": ["-e"] + command
        case "com.github.wez.wezterm": ["start", "--"] + command
        case "net.kovidgoyal.kitty": command
        default: nil
        }
    }

    private static func linkHandlers() -> [URL] { NSWorkspace.shared.urlsForApplications(toOpen: probe) }

    /// The apps that open `ssh://` links, plus the installed terminals above, by name.
    static func apps() -> [App] {
        var seen = Set<String>()
        let terminals = commandTerminals.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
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
        if !linkHandlers().contains(where: { Bundle(url: $0)?.bundleIdentifier == id }),
           let command = SSHCommand.arguments(url), let arguments = launchArguments(id, running: command) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.arguments = arguments
            configuration.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: app, configuration: configuration)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    private static func name(of app: URL) -> String {
        let name = FileManager.default.displayName(atPath: app.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
