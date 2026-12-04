import Foundation

/// Hand-written expression parser and evaluator. Never evaluates text with anything else.
public enum Calculator {
    static let maxLength = 256
    static let maxDepth = 64

    /// nil = the text is not a complete, valid expression or its value is not finite.
    public static func evaluate(_ text: String, angleUnit: CalculatorSettings.AngleUnit) -> Double? {
        // Scalars, not graphemes; the utf8 count is a cheap bound (<= 4 bytes per scalar) before counting.
        guard text.utf8.count <= maxLength * 4, text.unicodeScalars.count <= maxLength else { return nil }
        do {
            let tokens = try tokenize(Array(text.unicodeScalars))
            var parser = Parser(tokens: tokens, angleUnit: angleUnit)
            let value = try parser.parseAll()
            return value.isFinite ? value : nil
        } catch {
            return nil
        }
    }
}

private struct CalculatorError: Error {}

private enum Token: Equatable {
    case number(Double)
    case name(String)
    case plus, minus, times, divide, percent, power, lparen, rparen, degree
}

private func tokenize(_ s: [Unicode.Scalar]) throws -> [Token] {
    var tokens: [Token] = []
    var i = 0
    func isDigit(_ c: Unicode.Scalar) -> Bool { c.value >= 48 && c.value <= 57 }
    while i < s.count {
        let c = s[i]
        if c.properties.isWhitespace { i += 1; continue }
        if isDigit(c) || c == "." || c == "," {
            var digits = ""
            var separators = 0
            var hasDigit = false
            while i < s.count, isDigit(s[i]) || s[i] == "." || s[i] == "," {
                if isDigit(s[i]) { digits.unicodeScalars.append(s[i]); hasDigit = true }
                else { separators += 1; digits += "." }
                i += 1
            }
            guard hasDigit, separators <= 1 else { throw CalculatorError() }
            if digits.hasPrefix(".") { digits = "0" + digits }
            if digits.hasSuffix(".") { digits += "0" }
            // Exponent only when `e` is followed by digits (optionally signed); otherwise `e` is the constant.
            if i < s.count, s[i] == "e" || s[i] == "E" {
                var j = i + 1
                var sign = ""
                if j < s.count, s[j] == "+" || s[j] == "-" { sign = s[j] == "-" ? "-" : ""; j += 1 }
                if j < s.count, isDigit(s[j]) {
                    var exp = ""
                    while j < s.count, isDigit(s[j]) { exp.unicodeScalars.append(s[j]); j += 1 }
                    digits += "e" + sign + exp
                    i = j
                }
            }
            guard let value = Double(digits), value.isFinite else { throw CalculatorError() }
            tokens.append(.number(value))
            continue
        }
        if c.properties.isAlphabetic {
            var name = ""
            while i < s.count, s[i].properties.isAlphabetic { name.unicodeScalars.append(s[i]); i += 1 }
            tokens.append(.name(name.lowercased()))
            continue
        }
        switch c {
        case "+": tokens.append(.plus)
        case "-", "\u{2212}": tokens.append(.minus)
        case "*", "\u{00D7}", "\u{00B7}": tokens.append(.times)
        case "/", "\u{00F7}", ":": tokens.append(.divide)
        case "%": tokens.append(.percent)
        case "^": tokens.append(.power)
        case "(": tokens.append(.lparen)
        case ")": tokens.append(.rparen)
        case "\u{00B0}": tokens.append(.degree)
        default: throw CalculatorError()
        }
        i += 1
    }
    return tokens
}

private struct Value {
    var number: Double
    /// Explicitly marked as radians (by `°`, `deg`, `rad`).
    var radians = false
    /// Last operation was the percent suffix (drives `a + b%`).
    var percent = false
}

private struct Parser {
    let tokens: [Token]
    let angleUnit: CalculatorSettings.AngleUnit
    var pos = 0
    var depth = 0

    static let constants: [String: Double] = ["pi": .pi, "π": .pi, "e": M_E]
    static let functions: Set<String> = ["sqrt", "sin", "cos", "tan", "ln", "log", "abs", "round"]
    static let reserved: Set<String> = ["mod", "deg", "rad"]

    init(tokens: [Token], angleUnit: CalculatorSettings.AngleUnit) {
        self.tokens = tokens
        self.angleUnit = angleUnit
    }

    var peek: Token? { pos < tokens.count ? tokens[pos] : nil }

    mutating func parseAll() throws -> Double {
        let v = try parseSum()
        guard pos == tokens.count else { throw CalculatorError() }
        return v.number
    }

    func finite(_ x: Double) throws -> Double {
        guard x.isFinite else { throw CalculatorError() }
        return x
    }

    mutating func enter() throws {
        depth += 1
        if depth > Calculator.maxDepth { throw CalculatorError() }
    }

    mutating func leave() { depth -= 1 }

    // Level 1: + -
    mutating func parseSum() throws -> Value {
        var left = try parseProduct()
        while let t = peek, t == .plus || t == .minus {
            pos += 1
            let right = try parseProduct()
            let sign: Double = t == .plus ? 1 : -1
            let n: Double
            if right.percent { n = left.number + sign * left.number * right.number }
            else { n = left.number + sign * right.number }
            left = Value(number: try finite(n), radians: left.radians || right.radians)
        }
        return left
    }

    // Level 2: * / % mod and implicit multiplication
    mutating func parseProduct() throws -> Value {
        var left = try parseUnary()
        while let t = peek {
            switch t {
            case .times, .divide, .percent:
                pos += 1
                let right = try parseUnary()
                left = try combine(left, right, t)
            case .name(let n) where n == "mod":
                pos += 1
                let right = try parseUnary()
                left = try combine(left, right, .percent)
            case .lparen, .name:
                guard isImplicitMultiplicationAllowed else { throw CalculatorError() }
                let right = try parseUnary()
                left = try combine(left, right, .times)
            default:
                return left
            }
        }
        return left
    }

    /// Implicit multiplication only after a number or `)`.
    var isImplicitMultiplicationAllowed: Bool {
        guard pos > 0 else { return false }
        switch tokens[pos - 1] {
        case .number, .rparen: return true
        default: return false
        }
    }

    func combine(_ a: Value, _ b: Value, _ op: Token) throws -> Value {
        let r = a.radians || b.radians
        switch op {
        case .times: return Value(number: try finite(a.number * b.number), radians: r)
        case .divide:
            guard b.number != 0 else { throw CalculatorError() }
            return Value(number: try finite(a.number / b.number), radians: r)
        default:
            guard b.number != 0 else { throw CalculatorError() }
            return Value(number: try finite(fmod(a.number, b.number)), radians: r)
        }
    }

    // Level 3: unary sign
    mutating func parseUnary() throws -> Value {
        if let t = peek, t == .plus || t == .minus {
            pos += 1
            try enter(); defer { leave() }
            var v = try parseUnary()
            if t == .minus { v.number = -v.number }
            return v
        }
        return try parsePower()
    }

    // Level 4: ^ (right-associative, signed exponent)
    mutating func parsePower() throws -> Value {
        let base = try parsePostfix()
        guard peek == .power else { return base }
        pos += 1
        try enter(); defer { leave() }
        let exponent = try parseSignedPower()
        return Value(number: try finite(pow(base.number, exponent.number)))
    }

    mutating func parseSignedPower() throws -> Value {
        if let t = peek, t == .plus || t == .minus {
            pos += 1
            try enter(); defer { leave() }
            var v = try parseSignedPower()
            if t == .minus { v.number = -v.number }
            return v
        }
        return try parsePower()
    }

    // Level 5: postfix % ° deg rad
    mutating func parsePostfix() throws -> Value {
        var v = try parsePrimary()
        while let t = peek {
            switch t {
            case .degree:
                pos += 1
                v = Value(number: v.number * .pi / 180, radians: true)
            case .name("deg"):
                pos += 1
                v = Value(number: v.number * .pi / 180, radians: true)
            case .name("rad"):
                pos += 1
                v = Value(number: v.number, radians: true)
            case .percent:
                if startsArgument(at: pos + 1) { return v }  // remainder operator
                pos += 1
                v = Value(number: v.number / 100, radians: v.radians, percent: true)
            default:
                return v
            }
        }
        return v
    }

    func startsArgument(at index: Int) -> Bool {
        guard index < tokens.count else { return false }
        switch tokens[index] {
        case .number, .lparen: return true
        case .name(let n): return !Parser.reserved.contains(n)
        default: return false
        }
    }

    // Level 6: number, constant, function call, parentheses
    mutating func parsePrimary() throws -> Value {
        guard let t = peek else { throw CalculatorError() }
        switch t {
        case .number(let n):
            pos += 1
            return Value(number: n)
        case .lparen:
            pos += 1
            return try parseGroup()
        case .name(let n):
            if let c = Parser.constants[n] {
                pos += 1
                return Value(number: c)
            }
            guard Parser.functions.contains(n) else { throw CalculatorError() }
            pos += 1
            guard peek == .lparen else { throw CalculatorError() }
            pos += 1
            let arg = try parseGroup()
            return Value(number: try apply(n, arg))
        default:
            throw CalculatorError()
        }
    }

    /// Parses a sum and the closing parenthesis (the opening one is already consumed).
    mutating func parseGroup() throws -> Value {
        try enter(); defer { leave() }
        let v = try parseSum()
        guard peek == .rparen else { throw CalculatorError() }
        pos += 1
        return Value(number: v.number, radians: v.radians)
    }

    func apply(_ name: String, _ arg: Value) throws -> Double {
        let x = arg.number
        func angle() -> Double {
            arg.radians || angleUnit == .radians ? x : x * .pi / 180
        }
        func clean(_ y: Double) -> Double { abs(y) < 1e-15 ? 0 : y }
        switch name {
        case "sqrt": return try finite(x.squareRoot())
        case "sin": return clean(sin(angle()))
        case "cos": return clean(cos(angle()))
        case "tan":
            let a = angle()
            guard clean(cos(a)) != 0 else { throw CalculatorError() }
            return try finite(clean(tan(a)))
        case "ln": return try finite(log(x))
        case "log": return try finite(log10(x))
        case "abs": return abs(x)
        default: return x.rounded(.toNearestOrAwayFromZero)
        }
    }
}
