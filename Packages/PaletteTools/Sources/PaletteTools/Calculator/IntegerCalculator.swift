import Foundation

/// A number system for integer results and literals.
public enum NumberBase: String, Sendable, CaseIterable {
    case dec, hex, bin, oct

    public var radix: Int {
        switch self {
        case .dec: 10
        case .hex: 16
        case .bin: 2
        case .oct: 8
        }
    }

    /// "" for decimal.
    public var prefix: String {
        switch self {
        case .dec: ""
        case .hex: "0x"
        case .bin: "0b"
        case .oct: "0o"
        }
    }
}

public struct IntegerResult: Sendable, Equatable {
    public var value: Int64
    /// The system the result is shown in.
    public var base: NumberBase

    public init(value: Int64, base: NumberBase) {
        self.value = value
        self.base = base
    }
}

/// 64-bit integer expressions: base literals (`0x1F`, `ff hex`), bitwise operators and
/// `… in <system>`. Answers only text that uses at least one of those, so every other
/// expression stays with `Calculator`. Overflow, fractions, division by zero → nil.
public enum IntegerCalculator {
    static let connectors: Set<String> = ["in", "to", "na", "w"]

    public static func evaluate(_ text: String) -> IntegerResult? {
        guard text.utf8.count <= Calculator.maxLength * 4, text.unicodeScalars.count <= Calculator.maxLength else {
            return nil
        }
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        var target = NumberBase.dec
        var triggered = false
        if words.count >= 2, connectors.contains(words[words.count - 2].lowercased()) {
            guard let base = NumberBase(rawValue: words[words.count - 1].lowercased()) else { return nil }
            target = base
            triggered = true
            words.removeLast(2)
        }
        let expression = words.joined(separator: " ")
        guard !expression.isEmpty, let tokens = tokenize(Array(expression.unicodeScalars)) else { return nil }
        guard triggered || tokens.contains(where: \.triggersIntegerMode) else { return nil }
        var parser = IntParser(tokens: tokens)
        guard let value = parser.parseAll() else { return nil }
        return IntegerResult(value: value, base: target)
    }

    private static func tokenize(_ s: [Unicode.Scalar]) -> [IntToken]? {
        var tokens: [IntToken] = []
        var i = 0
        func isWordScalar(_ c: Unicode.Scalar) -> Bool {
            c.properties.isAlphabetic || (c.value >= 48 && c.value <= 57)
        }
        func skipSpaces(_ j: inout Int) {
            while j < s.count, s[j].properties.isWhitespace { j += 1 }
        }
        while i < s.count {
            let c = s[i]
            if c.properties.isWhitespace { i += 1; continue }
            if c == "." || c == "," { return nil }
            if isWordScalar(c) {
                var word = ""
                while i < s.count, isWordScalar(s[i]) { word.unicodeScalars.append(s[i]); i += 1 }
                if i < s.count, s[i] == "." || s[i] == "," { return nil }
                let lower = word.lowercased()
                // `0x1F`, `0b1010`, `0o17`
                if lower.count > 2, lower.hasPrefix("0"),
                    let base = [NumberBase.hex, .bin, .oct].first(where: { lower.hasPrefix($0.prefix) })
                {
                    guard let value = parse(String(lower.dropFirst(2)), base) else { return nil }
                    tokens.append(.number(value, marked: true))
                    continue
                }
                // `ff hex`, `1010 bin`, `10 dec`
                var j = i
                skipSpaces(&j)
                var next = ""
                var k = j
                while k < s.count, s[k].properties.isAlphabetic { next.unicodeScalars.append(s[k]); k += 1 }
                if !next.isEmpty, k == s.count || !isWordScalar(s[k]), let base = NumberBase(rawValue: next.lowercased()) {
                    guard let value = parse(lower, base) else { return nil }
                    tokens.append(.number(value, marked: true))
                    i = k
                    continue
                }
                if lower.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 }) {
                    guard let value = Int64(lower) else { return nil }
                    tokens.append(.number(value, marked: false))
                    continue
                }
                switch lower {
                case "and": tokens.append(.and)
                case "or": tokens.append(.or)
                case "xor": tokens.append(.xor)
                case "not": tokens.append(.not)
                case "mod": tokens.append(.remainder)
                default: return nil
                }
                continue
            }
            let next: Unicode.Scalar? = i + 1 < s.count ? s[i + 1] : nil
            switch c {
            case "+": tokens.append(.plus)
            case "-", "\u{2212}": tokens.append(.minus)
            case "*", "\u{00D7}", "\u{00B7}": tokens.append(.times)
            case "/", "\u{00F7}", ":": tokens.append(.divide)
            case "%": tokens.append(.remainder)
            case "^": tokens.append(.power)
            case "(": tokens.append(.lparen)
            case ")": tokens.append(.rparen)
            case "&": tokens.append(.and)
            case "|": tokens.append(.or)
            case "~": tokens.append(.not)
            case "<" where next == "<": tokens.append(.shiftLeft); i += 1
            case ">" where next == ">": tokens.append(.shiftRight); i += 1
            default: return nil
            }
            i += 1
        }
        return tokens
    }

    /// Up to 64 bits; hex, bin and oct read as a bit pattern (`0xFFFFFFFFFFFFFFFF` = -1).
    private static func parse(_ digits: String, _ base: NumberBase) -> Int64? {
        guard !digits.isEmpty else { return nil }
        if base == .dec { return Int64(digits) }
        return UInt64(digits, radix: base.radix).map { Int64(bitPattern: $0) }
    }
}

private enum IntToken: Equatable {
    /// `marked`: written with a base (prefix or system name).
    case number(Int64, marked: Bool)
    case plus, minus, times, divide, remainder, power, lparen, rparen
    case and, or, xor, not, shiftLeft, shiftRight

    var triggersIntegerMode: Bool {
        switch self {
        case .number(_, let marked): marked
        case .and, .or, .xor, .not, .shiftLeft, .shiftRight: true
        default: false
        }
    }
}

/// Lowest to highest: or, xor, and, shifts, + -, * / %, unary - + ~ not, ^ (right), primary.
private struct IntParser {
    let tokens: [IntToken]
    var pos = 0
    var depth = 0

    init(tokens: [IntToken]) { self.tokens = tokens }

    var peek: IntToken? { pos < tokens.count ? tokens[pos] : nil }

    mutating func parseAll() -> Int64? {
        guard let v = parseOr(), pos == tokens.count else { return nil }
        return v
    }

    mutating func binary(_ ops: [IntToken], _ next: (inout IntParser) -> Int64?, _ apply: (IntToken, Int64, Int64) -> Int64?) -> Int64? {
        guard var left = next(&self) else { return nil }
        while let t = peek, ops.contains(t) {
            pos += 1
            guard let right = next(&self), let v = apply(t, left, right) else { return nil }
            left = v
        }
        return left
    }

    mutating func parseOr() -> Int64? { binary([.or], { $0.parseXor() }) { _, a, b in a | b } }
    mutating func parseXor() -> Int64? { binary([.xor], { $0.parseAnd() }) { _, a, b in a ^ b } }
    mutating func parseAnd() -> Int64? { binary([.and], { $0.parseShift() }) { _, a, b in a & b } }

    mutating func parseShift() -> Int64? {
        binary([.shiftLeft, .shiftRight], { $0.parseSum() }) { t, a, b in
            guard (0...63).contains(b) else { return nil }
            return t == .shiftLeft ? a << b : a >> b
        }
    }

    mutating func parseSum() -> Int64? {
        binary([.plus, .minus], { $0.parseProduct() }) { t, a, b in
            let (v, overflow) = t == .plus ? a.addingReportingOverflow(b) : a.subtractingReportingOverflow(b)
            return overflow ? nil : v
        }
    }

    mutating func parseProduct() -> Int64? {
        binary([.times, .divide, .remainder], { $0.parseUnary() }) { t, a, b in
            switch t {
            case .times:
                let (v, overflow) = a.multipliedReportingOverflow(by: b)
                return overflow ? nil : v
            case .divide:
                guard b != 0 else { return nil }
                let (v, overflow) = a.dividedReportingOverflow(by: b)
                return overflow ? nil : v
            default:
                guard b != 0 else { return nil }
                let (v, overflow) = a.remainderReportingOverflow(dividingBy: b)
                return overflow ? nil : v
            }
        }
    }

    mutating func parseUnary() -> Int64? {
        guard let t = peek, t == .minus || t == .plus || t == .not else { return parsePower() }
        pos += 1
        depth += 1
        defer { depth -= 1 }
        guard depth <= Calculator.maxDepth, let v = parseUnary() else { return nil }
        switch t {
        case .minus:
            let (n, overflow) = Int64(0).subtractingReportingOverflow(v)
            return overflow ? nil : n
        case .not: return ~v
        default: return v
        }
    }

    mutating func parsePower() -> Int64? {
        guard let base = parsePrimary() else { return nil }
        guard peek == .power else { return base }
        pos += 1
        depth += 1
        defer { depth -= 1 }
        guard depth <= Calculator.maxDepth, let exponent = parseUnary(), exponent >= 0 else { return nil }
        var result: Int64 = 1
        for _ in 0..<min(exponent, 64) {
            let (v, overflow) = result.multipliedReportingOverflow(by: base)
            if overflow { return nil }
            result = v
        }
        if exponent > 64, abs(base) > 1 { return nil }
        if exponent > 64, base == -1 { return exponent % 2 == 0 ? 1 : -1 }
        return result
    }

    mutating func parsePrimary() -> Int64? {
        guard let t = peek else { return nil }
        switch t {
        case .number(let n, _):
            pos += 1
            return n
        case .lparen:
            pos += 1
            depth += 1
            defer { depth -= 1 }
            guard depth <= Calculator.maxDepth, let v = parseOr(), peek == .rparen else { return nil }
            pos += 1
            return v
        default:
            return nil
        }
    }
}

/// Text for an integer result.
public enum IntegerFormat {
    /// Digits in `base`, no prefix; hex upper case; negative values in hex, bin and oct as the
    /// 64-bit two's complement.
    public static func digits(_ value: Int64, base: NumberBase) -> String {
        if base == .dec { return String(value) }
        return String(UInt64(bitPattern: value), radix: base.radix, uppercase: true)
    }

    /// What the row shows: binary in groups of four, decimal with `grouping` every three digits.
    public static func display(_ result: IntegerResult, grouping: String) -> String {
        let text = digits(result.value, base: result.base)
        switch result.base {
        case .bin: return group(text, every: 4, with: " ")
        case .dec:
            guard !grouping.isEmpty else { return text }
            let negative = text.hasPrefix("-")
            let grouped = group(negative ? String(text.dropFirst()) : text, every: 3, with: grouping)
            return negative ? "-" + grouped : grouped
        default: return text
        }
    }

    /// What Option-Return copies: with `0x`, `0b` or `0o` (decimal as it is).
    public static func prefixed(_ result: IntegerResult) -> String {
        result.base.prefix + digits(result.value, base: result.base)
    }

    private static func group(_ text: String, every size: Int, with separator: String) -> String {
        var parts: [String] = []
        var rest = Substring(text)
        while rest.count > size {
            parts.insert(String(rest.suffix(size)), at: 0)
            rest = rest.dropLast(size)
        }
        parts.insert(String(rest), at: 0)
        return parts.joined(separator: separator)
    }
}
