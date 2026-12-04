import Foundation

/// Where a palette query in Tools goes: to the one tool whose prefix it starts with, or to every tool that answers
/// text without a prefix (in the registry's order).
public enum ToolRoute: Sendable {
    case prefixed(any PaletteTool, ToolQuery)
    case unprefixed([any PaletteTool], ToolQuery)
}

/// The tools that are on, and which of them a palette query is for.
public struct ToolRegistry: Sendable {
    public let tools: [any PaletteTool]

    public init(_ tools: [any PaletteTool]) {
        self.tools = tools
    }

    /// A tool whose prefix is the first word of `raw` (case ignored) followed by whitespace, with the text after it
    /// trimmed; otherwise the tools that answer without a prefix, given the whole text trimmed. Nil when the text is
    /// empty or nothing answers it.
    public func route(_ raw: String) -> ToolRoute? {
        let input = raw.drop(while: \.isWhitespace)
        let word = input.prefix(while: { !$0.isWhitespace })
        if !word.isEmpty, word.endIndex < input.endIndex {
            let typed = word.lowercased()
            if let tool = tools.first(where: { $0.prefixes.contains { $0.lowercased() == typed } }) {
                let text = input[word.endIndex...].trimmingCharacters(in: .whitespacesAndNewlines)
                return .prefixed(tool, ToolQuery(prefix: typed, text: text))
            }
        }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let answering = tools.filter(\.answersWithoutPrefix)
        guard !text.isEmpty, !answering.isEmpty else { return nil }
        return .unprefixed(answering, ToolQuery(prefix: nil, text: text))
    }
}
