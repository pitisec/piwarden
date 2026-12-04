import Foundation

/// An sRGB colour with 8-bit channels (stored as 0–1) and an alpha of 0–1.
public struct ColorValue: Sendable, Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    /// Channels are rounded to 8 bits; everything is clamped to 0–1.
    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        func channel(_ x: Double) -> Double { (min(max(x, 0), 1) * 255).rounded() / 255 }
        self.red = channel(red)
        self.green = channel(green)
        self.blue = channel(blue)
        self.alpha = (min(max(alpha, 0), 1) * 255).rounded() / 255
    }

    var bytes: (Int, Int, Int) { (Int(red * 255), Int(green * 255), Int(blue * 255)) }
    var isOpaque: Bool { alpha >= 1 }

    /// `#223678`, with alpha `#22367880`.
    public var hex: String {
        let (r, g, b) = bytes
        var parts = [r, g, b]
        if !isOpaque { parts.append(Int((alpha * 255).rounded())) }
        return "#" + parts.map { String(format: "%02X", $0) }.joined()
    }

    /// `rgb(34, 54, 120)`, with alpha `rgba(34, 54, 120, 0.5)`.
    public var rgb: String {
        let (r, g, b) = bytes
        return isOpaque ? "rgb(\(r), \(g), \(b))" : "rgba(\(r), \(g), \(b), \(Self.alphaText(alpha)))"
    }

    /// `hsl(226, 56%, 30%)`, with alpha `hsla(…, 0.25)`.
    public var hsl: String {
        let maxC = max(red, green, blue)
        let minC = min(red, green, blue)
        let l = (maxC + minC) / 2
        let d = maxC - minC
        var h = 0.0
        var s = 0.0
        if d > 0 {
            s = d / (1 - abs(2 * l - 1))
            if maxC == red { h = 60 * ((green - blue) / d).truncatingRemainder(dividingBy: 6) }
            else if maxC == green { h = 60 * ((blue - red) / d + 2) }
            else { h = 60 * ((red - green) / d + 4) }
            if h < 0 { h += 360 }
        }
        let body = "\(Int(h.rounded()) % 360), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%"
        return isOpaque ? "hsl(\(body))" : "hsla(\(body), \(Self.alphaText(alpha)))"
    }

    /// Up to two decimals, no trailing zeros: 0.5, 0.25, 0.5 for 128/255.
    static func alphaText(_ alpha: Double) -> String {
        var text = String(format: "%.2f", alpha)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// From HSL: hue 0–360, saturation and lightness 0–1.
    static func fromHSL(_ h: Double, _ s: Double, _ l: Double, alpha: Double) -> ColorValue {
        let c = (1 - abs(2 * l - 1)) * s
        let hp = h.truncatingRemainder(dividingBy: 360) / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Double, Double, Double)
        switch hp {
        case ..<1: (r, g, b) = (c, x, 0)
        case ..<2: (r, g, b) = (x, c, 0)
        case ..<3: (r, g, b) = (0, c, x)
        case ..<4: (r, g, b) = (0, x, c)
        case ..<5: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        let m = l - c / 2
        return ColorValue(red: r + m, green: g + m, blue: b + m, alpha: alpha)
    }
}

/// Reads `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa`, `rgb 34 54 120`, `rgb(34, 54, 120)`,
/// `rgba(…, 0.5)`, `hsl 220 50 30`, `hsl(220, 50%, 30%)` and `hsla(…, 0.5)`; nil for anything else.
public enum ColorParser {
    public static func parse(_ text: String) -> ColorValue? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard text.count <= 64 else { return nil }
        if text.hasPrefix("#") { return parseHex(text.dropFirst()) }
        let name: String
        let arguments: [String]
        /// CSS Color 4 gives the alpha after `/` with `rgb` and `hsl` too.
        var slashAlpha = false
        if let open = text.firstIndex(of: "(") {
            guard text.hasSuffix(")") else { return nil }
            name = text[..<open].trimmingCharacters(in: .whitespaces)
            let inside = text[text.index(after: open)..<text.index(before: text.endIndex)]
            if inside.contains(",") {
                arguments = inside.split(separator: ",", omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            } else {
                // CSS Color 4: `rgb(34 54 120 / 0.5)`.
                let halves = inside.split(separator: "/", omittingEmptySubsequences: false)
                guard halves.count <= 2 else { return nil }
                slashAlpha = halves.count == 2
                arguments = halves[0].split(whereSeparator: \.isWhitespace).map(String.init)
                    + (halves.count == 2 ? [halves[1].trimmingCharacters(in: .whitespaces)] : [])
            }
        } else {
            guard !text.contains(")") else { return nil }
            let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let first = words.first else { return nil }
            name = first
            // A comma after a number separates (`rgb 34, 54, 120`); inside one it is a decimal (`0,5`).
            arguments = words.dropFirst().map {
                ($0.hasSuffix(",") ? String($0.dropLast()) : $0).replacingOccurrences(of: ",", with: ".")
            }
        }
        guard arguments.allSatisfy({ !$0.isEmpty }) else { return nil }
        switch name {
        case "rgb", "rgba":
            guard arguments.count == (name == "rgb" && !slashAlpha ? 3 : 4) else { return nil }
            var channels: [Double] = []
            for argument in arguments.prefix(3) {
                guard argument.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(argument), n <= 255 else {
                    return nil
                }
                channels.append(Double(n) / 255)
            }
            guard let alpha = arguments.count == 4 ? fraction(arguments[3]) : 1 else { return nil }
            return ColorValue(red: channels[0], green: channels[1], blue: channels[2], alpha: alpha)
        case "hsl", "hsla":
            guard arguments.count == (name == "hsl" && !slashAlpha ? 3 : 4) else { return nil }
            func number(_ text: String, max: Double) -> Double? {
                let digits = text.hasSuffix("%") ? String(text.dropLast()) : text
                guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
                    let n = Double(digits), n <= max
                else { return nil }
                return n
            }
            guard let h = number(arguments[0], max: 360), let s = number(arguments[1], max: 100),
                let l = number(arguments[2], max: 100),
                let alpha = arguments.count == 4 ? fraction(arguments[3]) : 1
            else { return nil }
            return ColorValue.fromHSL(h, s / 100, l / 100, alpha: alpha)
        default:
            return nil
        }
    }

    /// 0–1.
    private static func fraction(_ text: String) -> Double? {
        guard text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let n = Double(text), n <= 1 else {
            return nil
        }
        return n
    }

    private static func parseHex(_ digits: Substring) -> ColorValue? {
        guard [3, 4, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit), digits.allSatisfy(\.isASCII) else {
            return nil
        }
        let pairs: [String] = digits.count <= 4
            ? digits.map { String([$0, $0]) }
            : stride(from: 0, to: digits.count, by: 2).map {
                let start = digits.index(digits.startIndex, offsetBy: $0)
                return String(digits[start..<digits.index(start, offsetBy: 2)])
            }
        let values = pairs.compactMap { UInt8($0, radix: 16) }.map { Double($0) / 255 }
        guard values.count == pairs.count else { return nil }
        return ColorValue(red: values[0], green: values[1], blue: values[2], alpha: values.count == 4 ? values[3] : 1)
    }
}

/// Opens the system colour panel on a colour (the app: `NSColorPanel`; tests: a fake).
public protocol ColorPanelOpening: Sendable {
    @MainActor func open(_ color: ColorValue)
}
