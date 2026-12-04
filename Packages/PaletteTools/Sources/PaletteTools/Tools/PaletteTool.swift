import Foundation

/// One of the command palette's tools: it answers what is typed after its prefix (`clip ` for the clipboard).
public protocol PaletteTool: Sendable {
    /// Stable, used to remember whether the tool is turned off: "converter".
    var id: String { get }
    /// The word that routes the palette to this tool, followed by whitespace: "clip".
    var prefix: String { get }
    /// For Settings: the tool's name, a one-line summary and an SF Symbol.
    var name: String { get }
    var summary: String { get }
    var symbol: String { get }
    /// The rows for `query` (typed after the prefix), under a section title that may depend on what was found.
    func results(for query: ToolQuery) async -> ToolSection
    /// The palette closed. Default: nothing.
    func sessionDidEnd()
}

extension PaletteTool {
    public func sessionDidEnd() {}
}

/// What was typed for a tool: its prefix (lowercased) and the text after it, trimmed.
public struct ToolQuery: Sendable, Equatable {
    public let prefix: String
    public let text: String

    public init(prefix: String, text: String) {
        self.prefix = prefix
        self.text = text
    }
}

/// A tool's answer: a section title ("Clipboard · JSON") and its rows.
public struct ToolSection: Sendable {
    public let title: String
    public let rows: [ToolResult]

    public init(title: String, rows: [ToolResult]) {
        self.title = title
        self.rows = rows
    }
}

/// One row. Without `perform` it only informs ("Nothing to convert on the clipboard"): Return does nothing.
public struct ToolResult: Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let symbol: String
    public let perform: (@MainActor @Sendable () async -> ToolOutcome)?

    public init(id: String, title: String, subtitle: String? = nil, symbol: String,
                perform: (@MainActor @Sendable () async -> ToolOutcome)?) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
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
