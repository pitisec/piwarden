import Foundation
import PaletteTools

/// Which of the command palette's tools are on (Settings › Tools): all of them unless turned off, so a new tool
/// arrives on.
enum PaletteToolSettings {
    /// Bool; no value means on.
    static let enabledKey = "paletteToolsEnabled"
    /// The ids of the tools turned off.
    static let disabledKey = "paletteToolsDisabled"

    /// Every tool, in the order Settings lists them.
    static let all: [any PaletteTool] = [CalculatorTool(access: PasteboardTextAccess()), SubnetTool(access: PasteboardTextAccess()),
                                          ColorTool(panel: SystemColorPanel(), access: PasteboardTextAccess()),
                                          MocksTool(access: PasteboardTextAccess()), apps, files, ConverterTool(access: PasteboardTextAccess())]

    /// Files and folders by name, in the folders allowed in Settings › Tools (Spotlight).
    private static let files = FilesTool(search: SpotlightFileSearch(), opener: WorkspaceAppOpener(),
                                         settings: { FileSearchAccess.settings }, allowedFolders: { FileSearchAccess.allowedPaths },
                                         askAccess: { openFileSettings() })

    /// Set by the app: Settings › Tools, from the palette's "Allow searching files" row.
    @MainActor static var openFileSettings: () -> Void = {}

    /// Installed apps: scanned on the first use of Tools and again when their folders change; picks remembered in
    /// the app's container so they rank higher.
    private static let apps: AppsTool = {
        let scanner = AppScanner()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let usage = JSONUsageStore(fileURL: support.appending(path: "palette-app-usage.json"))
        return AppsTool(opener: WorkspaceAppOpener(), usage: usage, watchedPaths: scanner.watchedPaths) { scanner.scan() }
    }()

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var disabledIDs: Set<String> { Set(UserDefaults.standard.stringArray(forKey: disabledKey) ?? []) }

    static func isOn(_ id: String) -> Bool { !disabledIDs.contains(id) }

    static func set(_ id: String, on: Bool) {
        var ids = disabledIDs
        if on { ids.remove(id) } else { ids.insert(id) }
        UserDefaults.standard.set(ids.sorted(), forKey: disabledKey)
    }

    /// The tools to ask: none when the whole feature is off.
    static var registry: ToolRegistry {
        guard isEnabled else { return ToolRegistry([]) }
        let off = disabledIDs
        return ToolRegistry(all.filter { !off.contains($0.id) })
    }
}
