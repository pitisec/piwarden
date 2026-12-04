import Foundation

/// Base64 of text: the UTF-8 bytes, standard alphabet with `=` padding on one line; decoding
/// also takes the URL alphabet, missing padding and text broken into lines.
public enum Base64Text {
    private static let allowedControls: Set<Unicode.Scalar> = ["\n", "\r", "\t"]
    static let minLength = 4
    /// Automatic recognition without padding needs at least this many characters.
    static let minUnpaddedRecognizedLength = 8
    /// From this many characters (whitespace removed) the length alone is a Base64 signal.
    static let signalLength = 16

    /// The UTF-8 bytes of the whole text (nothing trimmed), standard alphabet, padded, one line.
    public static func encode(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    /// The text `text` encodes, or nil when it is not Base64 of plain text: the decoding rules
    /// only, for decoding on request (`clip decode`). All whitespace is removed first; then at
    /// least 4 characters of one alphabet (standard `+/` or URL `-_`, not mixed), at most two `=`
    /// and only at the end, a length without `=` that does not leave 1 when divided by 4, and with
    /// `=` a total length that is a multiple of 4. The bytes must be non-empty valid UTF-8 with no
    /// control characters other than `\n`, `\r` and `\t`.
    public static func decode(_ text: String) -> String? {
        parse(text).flatMap(decoded)
    }

    /// Like `decode`, but nil also for text that does not look like Base64, so automatic
    /// recognition (`Base64Format`) leaves ordinary words (`file`, `User`) and short SHAs to plain
    /// text. It needs a signal (a trailing `=`, a digit, one of `+ / - _`, or at least 16
    /// characters without whitespace) and either `=` padding or at least 8 characters without `=`.
    public static func decodeRecognized(_ text: String) -> String? {
        guard let parsed = parse(text) else { return nil }
        let hasSignal = parsed.padding > 0 || parsed.hasDigitOrSymbol
            || parsed.body.utf8.count + parsed.padding >= signalLength
        guard hasSignal, parsed.padding > 0 || parsed.body.utf8.count >= minUnpaddedRecognizedLength else { return nil }
        return decoded(parsed)
    }

    /// The body in the standard alphabet (URL characters mapped), without `=`.
    private struct Parsed {
        var body = ""
        var padding = 0
        var hasDigitOrSymbol = false
    }

    /// One pass over the text that stops at the first character outside the alphabet, so large
    /// text that is not Base64 is rejected before anything is decoded. Checks every rule except
    /// the decoded bytes.
    private static func parse(_ text: String) -> Parsed? {
        var parsed = Parsed()
        var usesStandard = false
        var usesURL = false
        var bodyCount = 0
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace { continue }
            if scalar == "=" {
                parsed.padding += 1
                guard parsed.padding <= 2 else { return nil }
                continue
            }
            guard parsed.padding == 0 else { return nil }
            switch scalar {
            case "A"..."Z", "a"..."z":
                parsed.body.unicodeScalars.append(scalar)
            case "0"..."9":
                parsed.hasDigitOrSymbol = true
                parsed.body.unicodeScalars.append(scalar)
            case "+", "/":
                usesStandard = true
                parsed.hasDigitOrSymbol = true
                parsed.body.unicodeScalars.append(scalar)
            case "-", "_":
                usesURL = true
                parsed.hasDigitOrSymbol = true
                parsed.body.unicodeScalars.append(scalar == "-" ? "+" : "/")
            default:
                return nil
            }
            guard !(usesStandard && usesURL) else { return nil }
            bodyCount += 1
        }
        guard bodyCount + parsed.padding >= minLength, bodyCount % 4 != 1,
              parsed.padding == 0 || (bodyCount + parsed.padding) % 4 == 0 else { return nil }
        return parsed
    }

    /// The text the parsed body encodes, or nil when it is not plain text.
    private static func decoded(_ parsed: Parsed) -> String? {
        let count = parsed.body.utf8.count
        let padded = parsed.body + String(repeating: "=", count: (4 - count % 4) % 4)
        guard let data = Data(base64Encoded: padded),
              let decoded = String(validating: data, as: UTF8.self), !decoded.isEmpty,
              !decoded.unicodeScalars.contains(where: isForbiddenControl) else { return nil }
        return decoded
    }

    private static func isForbiddenControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.generalCategory == .control && !allowedControls.contains(scalar)
    }
}
