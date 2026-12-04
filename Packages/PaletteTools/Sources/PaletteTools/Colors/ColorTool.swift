import Foundation

/// Colours: a colour typed in Tools without a prefix (`#343434`, `rgb 34 54 120`, `hsl 220 50 30`) gives one row
/// with a swatch: Return opens the system colour panel on it, Option-Return copies the hex. From nextsol's `ColorProvider`.
public struct ColorTool: PaletteTool {
    public let id = "colors"
    public let prefixes: [String] = []
    public let answersWithoutPrefix = true
    public let symbol = "paintpalette"
    public var name: String { String(localized: "Colors", bundle: .module) }
    public var summary: String { String(localized: "Type a color, like #343434, rgb 34 54 120 or hsl 220 50 30", bundle: .module) }

    private let panel: any ColorPanelOpening
    private let access: any ClipboardTextAccess

    public init(panel: any ColorPanelOpening, access: any ClipboardTextAccess) {
        self.panel = panel
        self.access = access
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let title = String(localized: "Color", bundle: .module)
        guard query.prefix == nil, let color = ColorParser.parse(query.text) else { return ToolSection(title: title, rows: []) }
        let panel = panel
        let access = access
        let hex = color.hex
        return ToolSection(title: title, rows: [
            ToolResult(
                id: "color", title: hex, subtitle: color.rgb + " · " + color.hsl, symbol: symbol,
                color: ToolColor(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha),
                returnTitle: String(localized: "Adjust in the Color Panel", bundle: .module),
                alternate: ToolAction(title: String(localized: "Copy hex", bundle: .module)) {
                    access.write(hex)
                    return .dismiss(flash: String(localized: "Copied", bundle: .module))
                },
                perform: {
                    panel.open(color)
                    return .dismiss(flash: nil)
                })
        ])
    }
}
