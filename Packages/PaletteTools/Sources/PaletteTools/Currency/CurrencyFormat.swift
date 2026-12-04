import Foundation

/// Turns a converted amount into text with the calculator's separators. Digits come from POSIX
/// formatting, so the output never depends on the machine's locale.
///
/// Two decimal places; below 1 in magnitude up to 4 significant digits (at least 2 decimals).
public enum CurrencyFormat {
    /// What the row shows: grouped, in the chosen format.
    public static func amount(_ value: Double, format: CalculatorSettings.NumberFormat, system: CalculatorFormat.Separators) -> String {
        render(value, separators: CalculatorFormat.separators(for: format, system: system), grouped: true)
    }

    /// What Return copies: the chosen decimal separator, no grouping.
    public static func copyAmount(_ value: Double, format: CalculatorSettings.NumberFormat, system: CalculatorFormat.Separators) -> String {
        render(value, separators: CalculatorFormat.separators(for: format, system: system), grouped: false)
    }

    // MARK: - Implementation

    private static let minFractionDigits = 2
    private static let significantDigits = 4
    /// Bound for tiny values; anything smaller shows as zero.
    private static let maxFractionDigits = 12

    private static func render(_ value: Double, separators: CalculatorFormat.Separators, grouped: Bool) -> String {
        let value = value.isFinite && value != 0 ? value : 0
        let magnitude = abs(value)
        var fractionDigits = minFractionDigits
        if magnitude > 0, magnitude < 1 {
            let leadingZeros = -Int(floor(log10(magnitude))) - 1
            fractionDigits = min(max(minFractionDigits, leadingZeros + significantDigits), maxFractionDigits)
        }

        let fixed = String(format: "%.\(fractionDigits)f", magnitude)
        let parts = fixed.split(separator: ".", omittingEmptySubsequences: false)
        let integer = String(parts[0])
        var fraction = parts.count > 1 ? String(parts[1]) : ""
        while fraction.count > minFractionDigits, fraction.hasSuffix("0") { fraction.removeLast() }

        let isZero = !fixed.contains { $0 != "0" && $0 != "." }
        let sign = value < 0 && !isZero ? "-" : ""
        let integerText = grouped ? CalculatorFormat.group(integer, with: separators.grouping) : integer
        return sign + integerText + separators.decimal + fraction
    }
}
