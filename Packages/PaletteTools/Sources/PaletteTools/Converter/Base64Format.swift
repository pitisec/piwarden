import Foundation

/// Text that looks like Base64 of plain text (`Base64Text.decodeRecognized`: the decoding rules
/// plus a Base64 signal and length); it comes before JSON and plain text, so such text gets only
/// these options. Decoding is listed under the bare prefix, encoding again (last) only when its
/// word is typed. Text that only passes the decoding rules (`Zm9v`, `User`) is left to
/// `TextFormat`. An operation whose result is the text itself is left out.
public struct Base64Format: ClipboardFormat {
    public let name = "Base64"

    public init() {}

    public func recognize(_ text: String) -> RecognizedContent? {
        guard let decoded = Base64Text.decodeRecognized(text) else { return nil }
        let outputs: [(ConverterOperation, Bool, String)] = [
            (.base64Decode, true, decoded),
            (.base64Encode, false, Base64Text.encode(text)),
        ]
        let operations = outputs.compactMap { operation, isShown, output -> AvailableOperation? in
            guard output != text else { return nil }
            return AvailableOperation(operation: operation, isShownByDefault: isShown, preview: ConverterPreview.line(output))
        }
        return RecognizedContent(formatName: name, style: nil, operations: operations)
    }

    /// nil for an operation that is not a Base64 one, or text that is not Base64.
    public func apply(_ operation: ConverterOperation, to text: String) -> String? {
        guard let decoded = Base64Text.decodeRecognized(text) else { return nil }
        switch operation {
        case .base64Decode: return decoded
        case .base64Encode: return Base64Text.encode(text)
        case .pretty, .compact, .camelKeys, .snakeKeys, .upper, .lower, .pascal, .camel, .snake, .kebab: return nil
        }
    }
}
