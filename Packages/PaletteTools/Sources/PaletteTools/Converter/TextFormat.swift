import Foundation

/// Any non-empty text that is not a JSON object or array (`Base64Format` and `JSONFormat` come
/// first): letter case and naming styles through `TextCase`, then Base64 decoding (only for text
/// that passes the decoding rules but is not recognized automatically, such as `Zm9v`) and Base64
/// encoding. Its options appear only when their word is typed, and it never offers the
/// unprefixed "Konwerter" row.
public struct TextFormat: ClipboardFormat {
    public let name = String(localized: "Text", bundle: .module)
    public var offersOpenRow: Bool { false }

    public init() {}

    /// nil for text that is empty after trimming or is JSON. An operation whose result is the
    /// text itself is left out.
    public func recognize(_ text: String) -> RecognizedContent? {
        guard Self.isText(text) else { return nil }
        let operations = (ConverterOperation.textOperations + ConverterOperation.base64Operations).compactMap { operation -> AvailableOperation? in
            guard let output = Self.convert(operation, text) else { return nil }
            guard output != text else { return nil }
            return AvailableOperation(
                operation: operation, isShownByDefault: false, isShownBelowHistory: operation == .base64Encode,
                preview: ConverterPreview.line(output))
        }
        return RecognizedContent(formatName: name, style: nil, operations: operations)
    }

    /// nil for an operation that is not a text or Base64 one, text this format does not recognize,
    /// or decoding of text that is not Base64.
    public func apply(_ operation: ConverterOperation, to text: String) -> String? {
        guard Self.isText(text) else { return nil }
        return Self.convert(operation, text)
    }

    private static func convert(_ operation: ConverterOperation, _ text: String) -> String? {
        if operation == .base64Encode { return Base64Text.encode(text) }
        if operation == .base64Decode { return Base64Text.decode(text) }
        guard ConverterOperation.textOperations.contains(operation) else { return nil }
        return TextCase.apply(operation, to: text)
    }

    private static func isText(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && JSONDocument.parse(text) == nil
    }
}
