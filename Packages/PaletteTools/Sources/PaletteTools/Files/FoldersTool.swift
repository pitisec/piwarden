import Foundation

/// The Downloads and Desktop folders by their English names, for text typed in Tools without a prefix: from four
/// letters ("down", "desk") up to the whole name, ahead of every other tool. Return opens the folder in Finder,
/// Option-Return shows it in its enclosing folder.
public final class FoldersTool: PaletteTool {
    public let id = "folders"
    public let prefixes: [String] = []
    public let answersWithoutPrefix = true
    public let symbol = "folder"
    public var name: String { String(localized: "Downloads and Desktop", bundle: .module) }
    public var summary: String { String(localized: "Open Downloads or Desktop by typing its name", bundle: .module) }

    /// The fewest letters that bring a folder up.
    static let minLength = 4

    private struct Place {
        let keyword: String
        let folder: String
        let title: @Sendable () -> String
    }

    private let places: [Place] = [
        Place(keyword: "downloads", folder: "Downloads") { String(localized: "Downloads", bundle: .module) },
        Place(keyword: "desktop", folder: "Desktop") { String(localized: "Desktop", bundle: .module) },
    ]
    private let opener: any FileOpening
    private let homeDirectory: String

    /// - Parameter homeDirectory: Where Downloads and Desktop are.
    public init(opener: any FileOpening, homeDirectory: String = RealHome.path) {
        var home = homeDirectory
        while home.count > 1, home.hasSuffix("/") { home.removeLast() }
        self.opener = opener
        self.homeDirectory = home
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let title = String(localized: "Folders", bundle: .module)
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard query.prefix == nil, text.count >= Self.minLength else { return ToolSection(title: title, rows: []) }
        return ToolSection(title: title, rows: places.filter { $0.keyword.hasPrefix(text) }.map(row))
    }

    private func row(_ place: Place) -> ToolResult {
        let path = homeDirectory + "/" + place.folder
        let opener = opener
        let reveal = ToolAction(title: String(localized: "Show in Finder", bundle: .module)) {
            opener.revealInFinder(path: path)
            return .dismiss(flash: nil)
        }
        return ToolResult(id: path, title: place.title(), subtitle: "~/" + place.folder, symbol: "folder", filePath: path,
                          returnTitle: String(localized: "Open", bundle: .module), alternate: reveal) {
            _ = await opener.open(fileAt: path)
            return .dismiss(flash: nil)
        }
    }
}
