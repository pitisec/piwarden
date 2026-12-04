import Foundation

/// What a file or folder name must look like: fragments that appear in it in this order, either
/// from the start of the name or anywhere in it.
///
/// Behind the files and folders prefixes the text is split into fragments by spaces (and `*`),
/// matched from the start of the name; a leading `*` lets the first fragment start anywhere.
/// Without a prefix the whole text is one fragment matched anywhere (`contains`).
public struct NamePattern: Sendable, Equatable {
    public let fragments: [String]
    public let anywhere: Bool

    public init(fragments: [String], anywhere: Bool) {
        self.fragments = fragments
        self.anywhere = anywhere
    }

    /// No fragments: nothing to look for.
    public var isEmpty: Bool { fragments.isEmpty }

    /// The text typed after a files or folders prefix. A leading run of `*` and white space means
    /// anywhere when it holds a `*`; the rest is split on white space and `*`, and empty
    /// fragments are dropped.
    public static func parse(_ text: String) -> NamePattern {
        func separates(_ character: Character) -> Bool {
            character.isWhitespace || character == "*"
        }
        let lead = text.prefix(while: separates)
        let anywhere = lead.contains("*")
        let fragments = text.split(whereSeparator: separates).map(String.init)
        return NamePattern(fragments: fragments, anywhere: anywhere)
    }

    /// The whole text as one fragment, anywhere in the name (the list without a prefix).
    public static func contains(_ text: String) -> NamePattern {
        NamePattern(fragments: [text], anywhere: true)
    }
}
