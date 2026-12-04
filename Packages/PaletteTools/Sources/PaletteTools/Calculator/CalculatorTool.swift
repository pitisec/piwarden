import Foundation

/// The calculator: text typed in Tools without a prefix that is an expression (`2+2`, `sin(90)`, `35 dec in hex`)
/// gives one row with its result. From nextsol's `CalculatorProvider`, with its default settings.
public struct CalculatorTool: PaletteTool {
    public let id = "calculator"
    public let prefixes: [String] = []
    public let answersWithoutPrefix = true
    public let symbol = "equal.square"
    public var name: String { String(localized: "Calculator", bundle: .module) }
    public var summary: String { String(localized: "Type an expression, like 2+2, sin(90) or 35 dec in hex", bundle: .module) }

    private let access: any ClipboardTextAccess
    private let system: CalculatorFormat.Separators
    private let settings = CalculatorSettings.default

    public init(access: any ClipboardTextAccess, system: CalculatorFormat.Separators = .init(locale: .current)) {
        self.access = access
        self.system = system
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let title = String(localized: "Calculator", bundle: .module)
        guard query.prefix == nil else { return ToolSection(title: title, rows: []) }
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let integer = IntegerCalculator.evaluate(text) {
            return ToolSection(title: title, rows: [integerRow(integer, text: text)])
        }
        guard let value = Calculator.evaluate(text, angleUnit: settings.angleUnit) else { return ToolSection(title: title, rows: []) }
        let shown = CalculatorFormat.display(value, format: settings.numberFormat, system: system)
        let copy = CalculatorFormat.copyText(value, format: settings.numberFormat, system: system)
        let plain = CalculatorFormat.plainText(value)
        return ToolSection(title: title, rows: [
            row(text: text, result: shown, copy: copy,
                alternate: ToolAction(title: String(localized: "Copy with a dot", bundle: .module), perform: copying(plain)))
        ])
    }

    /// A 64-bit integer result (base literals, bitwise operators, `in <system>`): Return copies the digits,
    /// Option-Return (outside decimal) with the prefix.
    private func integerRow(_ result: IntegerResult, text: String) -> ToolResult {
        let grouping = CalculatorFormat.separators(for: settings.numberFormat, system: system).grouping
        let alternate = result.base == .dec ? nil
            : ToolAction(title: String(localized: "Copy with prefix", bundle: .module), perform: copying(IntegerFormat.prefixed(result)))
        return row(text: text, result: IntegerFormat.display(result, grouping: grouping),
                   copy: IntegerFormat.digits(result.value, base: result.base), alternate: alternate)
    }

    private func row(text: String, result: String, copy: String, alternate: ToolAction?) -> ToolResult {
        ToolResult(id: "result", title: text + " = " + result, symbol: symbol,
                   returnTitle: String(localized: "Copy", bundle: .module), alternate: alternate, perform: copying(copy))
    }

    /// Writes `text` to the clipboard as plain text, and the palette says so as it closes.
    private func copying(_ text: String) -> @MainActor @Sendable () async -> ToolOutcome {
        let access = access
        return {
            access.write(text)
            return .dismiss(flash: String(localized: "Copied", bundle: .module))
        }
    }
}
