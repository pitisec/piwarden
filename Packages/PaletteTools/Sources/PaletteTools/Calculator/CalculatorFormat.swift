import Foundation

/// Turns a calculator result into text. Digits are produced here with POSIX formatting, so
/// the output never depends on the machine's locale; only `Separators(locale:)` reads one.
public enum CalculatorFormat {
    public struct Separators: Sendable, Equatable {
        public var decimal: String
        /// "" = no grouping.
        public var grouping: String

        public init(decimal: String, grouping: String) {
            self.decimal = decimal
            self.grouping = grouping
        }

        /// From a locale (the system one in the app).
        public init(locale: Locale) {
            self.init(rawDecimal: locale.decimalSeparator ?? ".", rawGrouping: locale.groupingSeparator ?? "")
        }

        /// The parser reads only "." and "," as decimal separators. For any other decimal separator
        /// (e.g. Arabic "٫") use "." without grouping, so a copied result can always be pasted back.
        init(rawDecimal: String, rawGrouping: String) {
            if rawDecimal == "." || rawDecimal == "," {
                self.decimal = rawDecimal
                self.grouping = rawGrouping
            } else {
                self.decimal = "."
                self.grouping = ""
            }
        }
    }

    /// What the row shows: grouped, in the chosen format.
    public static func display(_ value: Double, format: CalculatorSettings.NumberFormat, system: Separators) -> String {
        render(value, separators: separators(for: format, system: system), grouped: true)
    }

    /// What Return copies: the chosen decimal separator, no grouping.
    public static func copyText(_ value: Double, format: CalculatorSettings.NumberFormat, system: Separators) -> String {
        render(value, separators: separators(for: format, system: system), grouped: false)
    }

    /// What Option-Return copies: always "1234.5".
    public static func plainText(_ value: Double) -> String {
        render(value, separators: Separators(decimal: ".", grouping: ""), grouped: false)
    }

    // MARK: - Implementation

    private static let narrowNoBreakSpace = "\u{202F}"
    private static let maxFractionDigits = 10
    private static let significantDigits = 12

    static func separators(for format: CalculatorSettings.NumberFormat, system: Separators) -> Separators {
        switch format {
        case .dot: Separators(decimal: ".", grouping: "")
        case .comma: Separators(decimal: ",", grouping: narrowNoBreakSpace)
        case .system: system
        }
    }

    private static func render(_ value: Double, separators: Separators, grouped: Bool) -> String {
        guard value.isFinite, value != 0 else { return "0" }
        let magnitude = abs(value)
        let sign = value < 0 ? "-" : ""

        // Round to 12 significant digits; the rounded exponent decides the notation.
        let scientific = String(format: "%.\(significantDigits - 1)e", magnitude)
        let exponent = Int(scientific.split(separator: "e")[1]) ?? 0
        // Exponent form from 1e15 up and below 1e-9, judged on the value rounded to 12 significant digits.
        if exponent >= 15 || exponent < -9 {
            return sign + exponentForm(magnitude, decimal: separators.decimal)
        }

        let rounded = Double(scientific) ?? magnitude
        let fixed = String(format: "%.\(maxFractionDigits)f", rounded)
        let parts = fixed.split(separator: ".", omittingEmptySubsequences: false)
        let integer = String(parts[0])
        var fraction = String(parts.count > 1 ? parts[1] : "")
        while fraction.hasSuffix("0") { fraction.removeLast() }

        let integerText = grouped ? group(integer, with: separators.grouping) : integer
        return sign + integerText + (fraction.isEmpty ? "" : separators.decimal + fraction)
    }

    private static func exponentForm(_ magnitude: Double, decimal: String) -> String {
        let text = String(format: "%.\(maxFractionDigits)e", magnitude)
        let halves = text.split(separator: "e")
        var mantissa = String(halves[0])
        if mantissa.contains(".") {
            while mantissa.hasSuffix("0") { mantissa.removeLast() }
            if mantissa.hasSuffix(".") { mantissa.removeLast() }
        }
        let exponent = Int(halves[1]) ?? 0
        return mantissa.replacingOccurrences(of: ".", with: decimal) + "e\(exponent)"
    }

    /// Groups by three from the right, only for integer parts of at least 5 digits.
    static func group(_ digits: String, with separator: String) -> String {
        guard !separator.isEmpty, digits.count >= 5 else { return digits }
        var out = ""
        for (offset, character) in digits.enumerated() {
            if offset > 0, (digits.count - offset) % 3 == 0 { out += separator }
            out.append(character)
        }
        return out
    }
}
