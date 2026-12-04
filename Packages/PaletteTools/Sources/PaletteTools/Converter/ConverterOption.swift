import Foundation

/// A conversion the converter offers, with its row title and the words that select it.
public enum ConverterOperation: String, Sendable, CaseIterable {
    case pretty, compact, camelKeys, snakeKeys
    case upper, lower, pascal, camel, snake, kebab
    case base64Decode, base64Encode

    /// The operations on plain text (`TextFormat`), in display order.
    public static let textOperations: [ConverterOperation] = [.upper, .lower, .pascal, .camel, .snake, .kebab]
    /// The Base64 operations, in display order (`Base64Format`; encoding also in `JSONFormat`,
    /// both hidden in `TextFormat`).
    public static let base64Operations: [ConverterOperation] = [.base64Decode, .base64Encode]

    /// The row title; `format` is the format's name ("JSON"). Text and Base64 operations ignore it.
    public func title(format: String) -> String {
        switch self {
        case .pretty: String(localized: "Format \(format)", bundle: .module)
        case .compact: String(localized: "Collapse \(format) to One Line", bundle: .module)
        case .camelKeys: String(localized: "Keys to camelCase", bundle: .module)
        case .snakeKeys: String(localized: "Keys to snake_case", bundle: .module)
        case .upper: String(localized: "To UPPERCASE", bundle: .module)
        case .lower: String(localized: "To lowercase", bundle: .module)
        case .pascal: String(localized: "To PascalCase", bundle: .module)
        case .camel: String(localized: "To camelCase", bundle: .module)
        case .snake: String(localized: "To snake_case", bundle: .module)
        case .kebab: String(localized: "To kebab-case", bundle: .module)
        case .base64Decode: String(localized: "Decode from Base64", bundle: .module)
        case .base64Encode: String(localized: "Encode to Base64", bundle: .module)
        }
    }

    /// Typing one of these after the clipboard prefix selects the operation: a prefix of the word
    /// (at least 2 characters) for a JSON operation, the whole word for a text or Base64 operation.
    public var words: [String] {
        switch self {
        case .pretty: ["format", "beautify", "sformatuj", "ładnie"]
        case .compact: ["min", "minify", "unbeautify", "zwiń", "zwin"]
        case .camelKeys: ["camel", "camelcase"]
        case .snakeKeys: ["snake", "snake_case"]
        case .upper: ["upper", "wielkie"]
        case .lower: ["lower", "małe", "male"]
        case .pascal: ["pascal", "pascalcase"]
        case .camel: ["camel", "camelcase"]
        case .snake: ["snake", "snake_case"]
        case .kebab: ["kebab", "kebab-case"]
        case .base64Decode: ["unbase64", "unb64", "decode", "odkoduj"]
        case .base64Encode: ["base64", "b64", "encode", "zakoduj"]
        }
    }

    static let minWordLength = 2
    /// Selects every text operation; not the word of any single operation.
    static let textSelectorWord = "case"
    /// Need the whole word: a short history search never pins one above the history.
    private static let wholeWordOperations = textOperations + base64Operations

    /// The operations `text` (typed after the prefix, trimmed, case ignored) asks for: nil for an
    /// empty text (show the default ones); otherwise the JSON operations with a word that starts
    /// with the text (at least 2 characters), the text and Base64 operations with a word equal to
    /// it and all text operations when it equals `case`. Text and Base64 operations need the whole word, so a short history search
    /// (`clip ca`, `clip lo`, `clip de`) never pins such an option above the history.
    static func selected(by text: String) -> Set<ConverterOperation>? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !typed.isEmpty else { return nil }
        var selected = Set<ConverterOperation>()
        if typed.count >= minWordLength {
            selected.formUnion(allCases.filter { operation in
                !wholeWordOperations.contains(operation) && operation.words.contains { $0.hasPrefix(typed) }
            })
        }
        selected.formUnion(wholeWordOperations.filter { $0.words.contains(typed) })
        if typed == textSelectorWord { selected.formUnion(textOperations) }
        return selected
    }
}

/// An operation that applies to the recognized content.
public struct AvailableOperation: Sendable, Equatable {
    public let operation: ConverterOperation
    /// Listed under the bare prefix; a hidden one still appears when its word is typed.
    public let isShownByDefault: Bool
    /// Listed under the bare prefix after the history (not pinned), so Return there still pastes
    /// the latest entry; pinned like any other option when its word is typed.
    public let isShownBelowHistory: Bool
    /// One line of the result (`ConverterPreview.line`).
    public let preview: String

    public init(operation: ConverterOperation, isShownByDefault: Bool, isShownBelowHistory: Bool = false, preview: String) {
        self.operation = operation
        self.isShownByDefault = isShownByDefault
        self.isShownBelowHistory = isShownBelowHistory
        self.preview = preview
    }
}

/// What a format found on the clipboard.
public struct RecognizedContent: Sendable, Equatable {
    /// "JSON".
    public let formatName: String
    /// "snake_case", "camelCase"; nil when mixed or unknown.
    public let style: String?
    /// In display order; an operation that cannot apply (a key collision) is left out.
    public let operations: [AvailableOperation]

    public init(formatName: String, style: String?, operations: [AvailableOperation]) {
        self.formatName = formatName
        self.style = style
        self.operations = operations
    }

    /// "JSON · snake_case", "JSON · camelCase", "JSON".
    public var summary: String {
        style.map { "\(formatName) · \($0)" } ?? formatName
    }

    /// The operations to list for `text` typed after the prefix (see `ConverterOperation.selected`).
    func shown(for text: String) -> [AvailableOperation] {
        guard let selected = ConverterOperation.selected(by: text) else {
            return operations.filter { $0.isShownByDefault || $0.isShownBelowHistory }
        }
        return operations.filter { selected.contains($0.operation) }
    }
}

/// The subtitle preview of a result.
public enum ConverterPreview {
    static let maxLength = 80

    /// Whitespace runs (line breaks included) become single spaces, the ends are trimmed; at most
    /// 80 characters, the last one "…" when the text was cut. Reads only the start of `text`.
    public static func line(_ text: String) -> String {
        var out = ""
        var count = 0
        var pendingSpace = false
        for character in text {
            if character.isWhitespace {
                pendingSpace = count > 0
                continue
            }
            if pendingSpace {
                guard count < maxLength else { return cut(out) }
                out.append(" ")
                count += 1
                pendingSpace = false
            }
            guard count < maxLength else { return cut(out) }
            out.append(character)
            count += 1
        }
        return out
    }

    /// `text` has exactly `maxLength` characters and more followed.
    private static func cut(_ text: String) -> String {
        String(text.dropLast()) + "…"
    }
}
