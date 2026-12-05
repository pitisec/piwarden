import Foundation

/// One of the command palette's tools: it answers what is typed after one of its prefixes (`clip ` for the clipboard),
/// or, when `answersWithoutPrefix`, any text typed in Tools without a prefix (the calculator).
public protocol PaletteTool: Sendable {
    /// Stable, used to remember whether the tool is turned off: "converter".
    var id: String { get }
    /// The words that route the palette to this tool, followed by whitespace: ["clip"]; none: only without a prefix.
    var prefixes: [String] { get }
    /// Asked for text typed in Tools without any tool's prefix. Default: false.
    var answersWithoutPrefix: Bool { get }
    /// For Settings: the tool's name, a one-line summary and an SF Symbol.
    var name: String { get }
    var summary: String { get }
    var symbol: String { get }
    /// The rows for `query` (typed after a prefix, or without one), under a section title that may depend on what was found.
    func results(for query: ToolQuery) async -> ToolSection
    /// The palette entered Tools: a chance to warm up (start a scan) before the first query. Default: nothing.
    func toolsDidOpen()
    /// The palette closed. Default: nothing.
    func sessionDidEnd()
}

extension PaletteTool {
    public var answersWithoutPrefix: Bool { false }
    public func toolsDidOpen() {}
    public func sessionDidEnd() {}
}

/// What was typed for a tool: the prefix used (lowercased; nil: none) and the text after it, trimmed.
public struct ToolQuery: Sendable, Equatable {
    public let prefix: String?
    public let text: String

    public init(prefix: String?, text: String) {
        self.prefix = prefix
        self.text = text
    }
}

/// A tool's answer: a section title ("Clipboard · JSON") and its rows.
public struct ToolSection: Sendable {
    public let title: String
    public let rows: [ToolResult]
    /// Shown under the field, not as a row (nothing to pick): how to write what is being typed ("$pesel …").
    public let note: String?

    public init(title: String, rows: [ToolResult], note: String? = nil) {
        self.title = title
        self.rows = rows
        self.note = note
    }
}

/// One row. Without `perform` it only informs ("Nothing to convert on the clipboard"): Return does nothing.
/// `returnTitle` names Return in the footer ("Copy"; nil: "Run"); `alternate` is what Option-Return does.
/// With a `filePath`, the row shows this file's icon instead of the symbol; with a `color`, a swatch of it.
public struct ToolResult: Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let symbol: String
    public let filePath: String?
    public let color: ToolColor?
    public let returnTitle: String?
    public let alternate: ToolAction?
    public let perform: (@MainActor @Sendable () async -> ToolOutcome)?

    public init(id: String, title: String, subtitle: String? = nil, symbol: String, filePath: String? = nil, color: ToolColor? = nil,
                returnTitle: String? = nil,
                alternate: ToolAction? = nil, perform: (@MainActor @Sendable () async -> ToolOutcome)?) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.filePath = filePath
        self.color = color
        self.returnTitle = returnTitle
        self.alternate = alternate
        self.perform = perform
    }
}

/// An sRGB colour for a row's swatch, each channel and the alpha 0–1.
public struct ToolColor: Sendable, Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

/// A row's second action (Option-Return), with its name for the footer.
public struct ToolAction: Sendable {
    public let title: String
    public let perform: @MainActor @Sendable () async -> ToolOutcome

    public init(title: String, perform: @escaping @MainActor @Sendable () async -> ToolOutcome) {
        self.title = title
        self.perform = perform
    }
}

/// What the palette does after a row ran.
public enum ToolOutcome: Sendable, Equatable {
    /// Close, saying `flash` in the footer for a moment first when there is one.
    case dismiss(flash: String?)
    /// Stay open as it is.
    case keepOpen
    /// Stay open with this text in the field.
    case setQuery(String)
}
