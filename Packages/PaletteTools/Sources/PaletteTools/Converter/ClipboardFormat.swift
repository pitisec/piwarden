import Foundation

/// A text format the converter understands (JSON, plain text).
public protocol ClipboardFormat: Sendable {
    /// Shown in titles and subtitles: "JSON".
    var name: String { get }
    /// nil unless `text` is in this format. Can be slow on large text: call it off the main actor.
    func recognize(_ text: String) -> RecognizedContent?
    /// The converted text; nil when `text` is not in this format or the operation cannot apply.
    func apply(_ operation: ConverterOperation, to text: String) -> String?
    /// Whether the unprefixed "Konwerter" row is shown for this format's content (default true).
    var offersOpenRow: Bool { get }
}

extension ClipboardFormat {
    public var offersOpenRow: Bool { true }
}

/// JSON objects and arrays, through `JSONDocument` (key order and number spelling are kept).
public struct JSONFormat: ClipboardFormat {
    public let name = "JSON"

    public init() {}

    public func recognize(_ text: String) -> RecognizedContent? {
        guard let value = JSONDocument.parse(text) else { return nil }
        let isPretty = JSONDocument.isPretty(text)
        let pretty = JSONDocument.pretty(value)
        let compact = JSONDocument.compact(value)
        let style = KeyCase.style(of: value)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        var operations = [
            AvailableOperation(operation: .pretty, isShownByDefault: trimmed != pretty, preview: ConverterPreview.line(pretty)),
            AvailableOperation(operation: .compact, isShownByDefault: isPretty, preview: ConverterPreview.line(compact)),
        ]
        // Without a multi-word key neither renaming would change anything.
        let keyOperations = KeyCase.hasMultiWordKeys(value)
            ? [(ConverterOperation.camelKeys, KeyStyle.camel), (.snakeKeys, .snake)] : []
        for (operation, target) in keyOperations {
            guard let renamed = Self.renamingKeys(value, for: operation) else { continue }
            let output = isPretty ? JSONDocument.pretty(renamed) : JSONDocument.compact(renamed)
            operations.append(AvailableOperation(
                operation: operation, isShownByDefault: style != target, preview: ConverterPreview.line(output)))
        }
        let encoded = Base64Text.encode(text)
        operations.append(AvailableOperation(
            operation: .base64Encode, isShownByDefault: false, isShownBelowHistory: true,
            preview: ConverterPreview.line(encoded)))
        let label: String? = switch style {
        case .snake: "snake_case"
        case .camel: "camelCase"
        case .unknown: nil
        }
        return RecognizedContent(formatName: name, style: label, operations: operations)
    }

    /// Key conversions keep the layout: pretty input stays pretty (2 spaces), one line stays compact.
    /// Base64 encoding takes the text exactly as it is.
    public func apply(_ operation: ConverterOperation, to text: String) -> String? {
        guard let value = JSONDocument.parse(text) else { return nil }
        switch operation {
        case .pretty:
            return JSONDocument.pretty(value)
        case .compact:
            return JSONDocument.compact(value)
        case .camelKeys, .snakeKeys:
            guard let renamed = Self.renamingKeys(value, for: operation) else { return nil }
            return JSONDocument.isPretty(text) ? JSONDocument.pretty(renamed) : JSONDocument.compact(renamed)
        case .base64Encode:
            return Base64Text.encode(text)
        case .upper, .lower, .pascal, .camel, .snake, .kebab, .base64Decode:
            return nil
        }
    }

    /// nil for a key collision or an operation that does not rename keys.
    private static func renamingKeys(_ value: JSONValue, for operation: ConverterOperation) -> JSONValue? {
        switch operation {
        case .camelKeys: KeyCase.renamingKeys(value) { KeyCase.camel($0) }
        case .snakeKeys: KeyCase.renamingKeys(value) { KeyCase.snake($0) }
        case .pretty, .compact, .upper, .lower, .pascal, .camel, .snake, .kebab, .base64Decode, .base64Encode: nil
        }
    }
}
