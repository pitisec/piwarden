import Foundation

/// The tools that are on, and which one a palette query is for.
public struct ToolRegistry: Sendable {
    public let tools: [any PaletteTool]

    public init(_ tools: [any PaletteTool]) {
        self.tools = tools
    }

    /// The tool whose prefix is the first word of `raw` (case ignored) followed by whitespace, with the text after it
    /// trimmed; nil when there is none, or when the palette already has scope chips (`#folder`, `@account`, `>`…).
    public func match(_ raw: String, hasScopes: Bool) -> (tool: any PaletteTool, query: ToolQuery)? {
        guard !hasScopes else { return nil }
        let input = raw.drop(while: \.isWhitespace)
        let word = input.prefix(while: { !$0.isWhitespace })
        guard !word.isEmpty, word.endIndex < input.endIndex else { return nil }
        let typed = word.lowercased()
        guard let tool = tools.first(where: { $0.prefix.lowercased() == typed }) else { return nil }
        let text = input[word.endIndex...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (tool, ToolQuery(prefix: typed, text: text))
    }
}
