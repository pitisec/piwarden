import Foundation

/// A JSON tree that keeps the text exactly as written: key order, number spelling and string
/// escapes. Object keys and `.string` values hold the raw text between the quotes (still escaped);
/// `JSONDocument.decodeString(raw:)` turns it into the actual text.
public indirect enum JSONValue: Sendable, Equatable {
    case object([(key: String, value: JSONValue)])
    case array([JSONValue])
    case string(raw: String)
    case number(raw: String)
    case bool(Bool)
    case null

    public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case let (.object(a), .object(b)):
            a.count == b.count && zip(a, b).allSatisfy { $0.key == $1.key && $0.value == $1.value }
        case let (.array(a), .array(b)): a == b
        case let (.string(a), .string(b)): a == b
        case let (.number(a), .number(b)): a == b
        case let (.bool(a), .bool(b)): a == b
        case (.null, .null): true
        default: false
        }
    }
}

/// Hand-written JSON parser and printer (no `JSONSerialization`: it reorders keys and rewrites numbers).
public enum JSONDocument {
    /// Deeper nesting is treated as not JSON.
    static let maxDepth = 512

    /// nil unless the text is a JSON object or array (surrounding whitespace allowed).
    public static func parse(_ text: String) -> JSONValue? {
        var text = text
        return text.withUTF8 { bytes in
            var parser = Parser(bytes: bytes)
            return parser.parseDocument()
        }
    }

    /// 2-space indent, `"key": value`, empty containers inline, no trailing newline.
    public static func pretty(_ value: JSONValue) -> String {
        var out = ""
        write(value, to: &out, indent: 0, pretty: true)
        return out
    }

    /// No whitespace at all.
    public static func compact(_ value: JSONValue) -> String {
        var out = ""
        write(value, to: &out, indent: 0, pretty: false)
        return out
    }

    /// True when the text has a line break between its first and last non-whitespace character
    /// outside string literals.
    public static func isPretty(_ text: String) -> Bool {
        var inString = false
        var escaped = false
        var pendingNewline = false
        var seenContent = false
        for byte in text.utf8 {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\n"), UInt8(ascii: "\r"):
                if seenContent { pendingNewline = true }
            case UInt8(ascii: " "), UInt8(ascii: "\t"):
                break
            default:
                if pendingNewline { return true }
                seenContent = true
                if byte == UInt8(ascii: "\"") { inString = true }
            }
        }
        return false
    }

    /// Decodes the raw (escaped) text of a JSON string. Lone surrogates become U+FFFD.
    public static func decodeString(raw: String) -> String {
        guard raw.utf8.contains(UInt8(ascii: "\\")) else { return raw }
        var scalars = String.UnicodeScalarView()
        var iterator = raw.unicodeScalars.makeIterator()
        var pendingHigh: UInt32?
        func flushHigh() {
            if pendingHigh != nil { scalars.append("\u{FFFD}"); pendingHigh = nil }
        }
        while let scalar = iterator.next() {
            guard scalar == "\\", let escape = iterator.next() else {
                flushHigh()
                scalars.append(scalar)
                continue
            }
            let simple: Unicode.Scalar? = switch escape {
            case "\"": "\""
            case "\\": "\\"
            case "/": "/"
            case "b": "\u{08}"
            case "f": "\u{0C}"
            case "n": "\n"
            case "r": "\r"
            case "t": "\t"
            default: nil
            }
            if let simple {
                flushHigh()
                scalars.append(simple)
                continue
            }
            // `\uXXXX` (the parser has validated the escapes).
            var code: UInt32 = 0
            for _ in 0..<4 {
                guard let digit = iterator.next(), let value = hexValue(digit) else { break }
                code = code << 4 | value
            }
            switch code {
            case 0xD800...0xDBFF:
                flushHigh()
                pendingHigh = code
            case 0xDC00...0xDFFF:
                if let high = pendingHigh {
                    let combined = 0x10000 + ((high - 0xD800) << 10) + (code - 0xDC00)
                    scalars.append(Unicode.Scalar(combined) ?? "\u{FFFD}")
                    pendingHigh = nil
                } else {
                    scalars.append("\u{FFFD}")
                }
            default:
                flushHigh()
                scalars.append(Unicode.Scalar(code) ?? "\u{FFFD}")
            }
        }
        flushHigh()
        return String(scalars)
    }

    /// Raw JSON string text for `text` with only the escapes JSON requires.
    public static func encodeString(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case _ where scalar.value < 0x20:
                let hex = String(scalar.value, radix: 16)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    private static func hexValue(_ scalar: Unicode.Scalar) -> UInt32? {
        switch scalar.value {
        case 0x30...0x39: scalar.value - 0x30
        case 0x41...0x46: scalar.value - 0x41 + 10
        case 0x61...0x66: scalar.value - 0x61 + 10
        default: nil
        }
    }

    private static func write(_ value: JSONValue, to out: inout String, indent: Int, pretty: Bool) {
        switch value {
        case let .object(members):
            guard !members.isEmpty else { out += "{}"; return }
            out += "{"
            for (index, member) in members.enumerated() {
                if index > 0 { out += "," }
                if pretty { newline(&out, indent: indent + 1) }
                out += "\""
                out += member.key
                out += pretty ? "\": " : "\":"
                write(member.value, to: &out, indent: indent + 1, pretty: pretty)
            }
            if pretty { newline(&out, indent: indent) }
            out += "}"
        case let .array(items):
            guard !items.isEmpty else { out += "[]"; return }
            out += "["
            for (index, item) in items.enumerated() {
                if index > 0 { out += "," }
                if pretty { newline(&out, indent: indent + 1) }
                write(item, to: &out, indent: indent + 1, pretty: pretty)
            }
            if pretty { newline(&out, indent: indent) }
            out += "]"
        case let .string(raw):
            out += "\""
            out += raw
            out += "\""
        case let .number(raw):
            out += raw
        case let .bool(flag):
            out += flag ? "true" : "false"
        case .null:
            out += "null"
        }
    }

    private static func newline(_ out: inout String, indent: Int) {
        out += "\n"
        for _ in 0..<indent { out += "  " }
    }
}

/// Recursive-descent parser over UTF-8 bytes; strings and numbers are sliced, never rebuilt.
private struct Parser {
    let bytes: UnsafeBufferPointer<UInt8>
    var index = 0
    var depth = 0

    init(bytes: UnsafeBufferPointer<UInt8>) {
        self.bytes = bytes
    }

    mutating func parseDocument() -> JSONValue? {
        // A UTF-8 byte order mark is not part of the document.
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { index = 3 }
        skipWhitespace()
        guard index < bytes.count, bytes[index] == UInt8(ascii: "{") || bytes[index] == UInt8(ascii: "[")
        else { return nil }
        guard let value = parseValue() else { return nil }
        skipWhitespace()
        return index == bytes.count ? value : nil
    }

    private mutating func skipWhitespace() {
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\n"), UInt8(ascii: "\r"): index += 1
            default: return
            }
        }
    }

    private mutating func consume(_ byte: UInt8) -> Bool {
        guard index < bytes.count, bytes[index] == byte else { return false }
        index += 1
        return true
    }

    private mutating func parseValue() -> JSONValue? {
        guard index < bytes.count else { return nil }
        switch bytes[index] {
        case UInt8(ascii: "{"): return parseObject()
        case UInt8(ascii: "["): return parseArray()
        case UInt8(ascii: "\""): return parseString().map { .string(raw: $0) }
        case UInt8(ascii: "t"): return parseLiteral("true", .bool(true))
        case UInt8(ascii: "f"): return parseLiteral("false", .bool(false))
        case UInt8(ascii: "n"): return parseLiteral("null", .null)
        default: return parseNumber()
        }
    }

    private mutating func parseObject() -> JSONValue? {
        depth += 1
        guard depth <= JSONDocument.maxDepth else { return nil }
        defer { depth -= 1 }
        index += 1
        var members: [(key: String, value: JSONValue)] = []
        skipWhitespace()
        if consume(UInt8(ascii: "}")) { return .object(members) }
        while true {
            skipWhitespace()
            guard let key = parseString() else { return nil }
            skipWhitespace()
            guard consume(UInt8(ascii: ":")) else { return nil }
            skipWhitespace()
            guard let value = parseValue() else { return nil }
            members.append((key: key, value: value))
            skipWhitespace()
            if consume(UInt8(ascii: ",")) { continue }
            guard consume(UInt8(ascii: "}")) else { return nil }
            return .object(members)
        }
    }

    private mutating func parseArray() -> JSONValue? {
        depth += 1
        guard depth <= JSONDocument.maxDepth else { return nil }
        defer { depth -= 1 }
        index += 1
        var items: [JSONValue] = []
        skipWhitespace()
        if consume(UInt8(ascii: "]")) { return .array(items) }
        while true {
            skipWhitespace()
            guard let value = parseValue() else { return nil }
            items.append(value)
            skipWhitespace()
            if consume(UInt8(ascii: ",")) { continue }
            guard consume(UInt8(ascii: "]")) else { return nil }
            return .array(items)
        }
    }

    /// Returns the raw text between the quotes after validating escapes and control characters.
    private mutating func parseString() -> String? {
        guard consume(UInt8(ascii: "\"")) else { return nil }
        let start = index
        while index < bytes.count {
            let byte = bytes[index]
            switch byte {
            case UInt8(ascii: "\""):
                let raw = String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<index]), as: UTF8.self)
                index += 1
                return raw
            case UInt8(ascii: "\\"):
                index += 1
                guard index < bytes.count else { return nil }
                switch bytes[index] {
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"), UInt8(ascii: "b"),
                     UInt8(ascii: "f"), UInt8(ascii: "n"), UInt8(ascii: "r"), UInt8(ascii: "t"):
                    index += 1
                case UInt8(ascii: "u"):
                    index += 1
                    guard index + 4 <= bytes.count else { return nil }
                    for offset in 0..<4 where !Self.isHex(bytes[index + offset]) { return nil }
                    index += 4
                default:
                    return nil
                }
            case 0..<0x20:
                return nil
            default:
                index += 1
            }
        }
        return nil
    }

    private static func isHex(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "a")...UInt8(ascii: "f"),
             UInt8(ascii: "A")...UInt8(ascii: "F"): true
        default: false
        }
    }

    private mutating func parseLiteral(_ word: StaticString, _ value: JSONValue) -> JSONValue? {
        let count = word.utf8CodeUnitCount
        guard index + count <= bytes.count else { return nil }
        let expected = UnsafeBufferPointer(start: word.utf8Start, count: count)
        for offset in 0..<count where bytes[index + offset] != expected[offset] { return nil }
        index += count
        return value
    }

    /// `-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?`
    private mutating func parseNumber() -> JSONValue? {
        let start = index
        _ = consume(UInt8(ascii: "-"))
        guard index < bytes.count, isDigit(bytes[index]) else { return nil }
        if bytes[index] == UInt8(ascii: "0") {
            index += 1
        } else {
            skipDigits()
        }
        if consume(UInt8(ascii: ".")) {
            guard index < bytes.count, isDigit(bytes[index]) else { return nil }
            skipDigits()
        }
        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            index += 1
            if !consume(UInt8(ascii: "+")) { _ = consume(UInt8(ascii: "-")) }
            guard index < bytes.count, isDigit(bytes[index]) else { return nil }
            skipDigits()
        }
        let raw = String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<index]), as: UTF8.self)
        return .number(raw: raw)
    }

    private func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }

    private mutating func skipDigits() {
        while index < bytes.count, isDigit(bytes[index]) { index += 1 }
    }
}
