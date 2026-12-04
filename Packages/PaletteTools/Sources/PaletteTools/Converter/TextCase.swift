import Foundation

/// Letter case and naming styles of plain text. UPPER and lower change the whole text; the
/// naming styles (Pascal, camel, snake, kebab) rewrite each line on its own, keeping line endings
/// and empty lines. All conversions are linear in the length of the text.
public enum TextCase {
    /// Punctuation that separates words, besides whitespace and camelCase boundaries.
    private static let punctuationSeparators: Set<Character> = ["_", "-", ".", "/"]

    /// Whitespace (a space, a tab, a non-breaking space; line breaks never reach a line) or
    /// one of `_ - . /`.
    private static func isSeparator(_ character: Character) -> Bool {
        character.isWhitespace || punctuationSeparators.contains(character)
    }

    /// The words of one line: split at whitespace, `_`, `-`, `.` and `/` (a run of them counts as
    /// one, and those at the ends are dropped), then at camelCase boundaries with the acronym rule
    /// of `KeyCase.snake` (`HTMLParser` → `HTML`, `Parser`; `item2Count` → `item2`, `Count`). Any
    /// other character belongs to its word.
    public static func words(in line: Substring) -> [Substring] {
        line.split(whereSeparator: isSeparator).flatMap { KeyCase.camelWords(in: $0) }
    }

    /// `text` converted by a text operation; any other operation returns `text` unchanged.
    public static func apply(_ operation: ConverterOperation, to text: String) -> String {
        switch operation {
        case .upper: text.uppercased()
        case .lower: text.lowercased()
        case .pascal: eachLine(of: text) { words in words.map(capitalized).joined() }
        case .camel:
            eachLine(of: text) { words in
                words[0].lowercased() + words.dropFirst().map(capitalized).joined()
            }
        case .snake: eachLine(of: text) { words in words.map { $0.lowercased() }.joined(separator: "_") }
        case .kebab: eachLine(of: text) { words in words.map { $0.lowercased() }.joined(separator: "-") }
        case .pretty, .compact, .camelKeys, .snakeKeys, .base64Decode, .base64Encode: text
        }
    }

    /// `HTML` → `Html`, `zażółć` → `Zażółć`; the first character is title-cased, not upper-cased
    /// (`ßtraße` → `Sstraße`, `ǆungla` → `ǅungla`).
    private static func capitalized(_ word: Substring) -> String {
        guard let first = word.first else { return "" }
        return String(first).capitalized + word.dropFirst().lowercased()
    }

    /// Rebuilds every line from its words with `join` (never called with no words); a line
    /// without a letter or digit, and every line ending, stays as it is.
    private static func eachLine(of text: String, _ join: ([Substring]) -> String) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count)
        func convert(_ line: Substring) {
            let words = words(in: line)
            guard !words.isEmpty, line.contains(where: { $0.isLetter || $0.isNumber }) else {
                out += line
                return
            }
            out += join(words)
        }
        var lineStart = text.startIndex
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            let next = text.index(after: index)
            if char.isNewline {
                convert(text[lineStart..<index])
                out.append(char)
                lineStart = next
            }
            index = next
        }
        convert(text[lineStart...])
        return out
    }
}
