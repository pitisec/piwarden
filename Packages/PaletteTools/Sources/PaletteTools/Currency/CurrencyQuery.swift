import Foundation

/// A typed conversion such as `12 usd in pln`, `$12 to €` or `12*3 eur` (no target: the caller's default).
public struct CurrencyQuery: Sendable, Equatable {
    public let amount: Double
    /// Uppercased ISO code.
    public let source: String
    /// Uppercased ISO code; nil when the text names no target.
    public let target: String?

    public init(amount: Double, source: String, target: String?) {
        self.amount = amount
        self.source = source
        self.target = target
    }

    /// nil when `text` isn't a conversion. `isKnown` decides which 3-letter codes count (it gets
    /// them uppercased); symbols (`$`, `€`, `£`, `zł`) always count.
    ///
    /// Syntax: `<amount><currency> [<in|to|na|w> <currency>]`, case-insensitive, the space before
    /// the currency optional; `$`, `€` and `£` may also stand before the amount. The amount is a
    /// calculator expression with at least one digit (so `$uuid` or `$pi` never match).
    public static func parse(_ text: String, angleUnit: CalculatorSettings.AngleUnit,
                             isKnown: (String) -> Bool) -> CurrencyQuery? {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)

        var target: String?
        if words.count >= 3, connectors.contains(words[words.count - 2].lowercased()),
           let code = currency(words[words.count - 1], isKnown: isKnown) {
            target = code
            words.removeLast(2)
        }

        let rest = words.joined(separator: " ")
        guard let (source, amountText) = splitSource(rest, isKnown: isKnown),
              amountText.contains(where: { $0.isASCII && $0.isNumber }),
              let amount = Calculator.evaluate(amountText, angleUnit: angleUnit)
        else { return nil }
        return CurrencyQuery(amount: amount, source: source, target: target)
    }

    // MARK: - Implementation

    private static let connectors: Set<String> = ["in", "to", "na", "w"]
    /// Lowercased symbol → ISO code.
    private static let symbols: [String: String] = ["$": "USD", "€": "EUR", "£": "GBP", "zł": "PLN"]
    /// Symbols allowed before the amount.
    private static let prefixSymbols: [String] = ["$", "€", "£"]

    /// A whole word as a currency: a symbol or a known 3-letter code.
    private static func currency(_ word: String, isKnown: (String) -> Bool) -> String? {
        let lower = word.lowercased()
        if let code = symbols[lower] { return code }
        guard lower.count == 3, lower.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        let code = lower.uppercased()
        return isKnown(code) ? code : nil
    }

    /// Splits `<amount><currency>` or `<symbol><amount>` into the code and the amount text.
    private static func splitSource(_ text: String, isKnown: (String) -> Bool) -> (String, String)? {
        func strip(_ count: Int, fromEnd: Bool) -> String {
            String(fromEnd ? text.dropLast(count) : text.dropFirst(count)).trimmingCharacters(in: .whitespaces)
        }
        for (symbol, code) in symbols where text.suffix(symbol.count).lowercased() == symbol {
            return (code, strip(symbol.count, fromEnd: true))
        }
        if text.count > 3, let before = text.dropLast(3).last, !before.isLetter,
           let code = currency(String(text.suffix(3)), isKnown: isKnown) {
            return (code, strip(3, fromEnd: true))
        }
        for symbol in prefixSymbols where text.hasPrefix(symbol) {
            guard let code = symbols[symbol] else { continue }
            return (code, strip(symbol.count, fromEnd: false))
        }
        return nil
    }

    /// Active ISO 4217 codes plus XDR (in the NBP table); precious metals and test codes left out.
    public static let isoCodes: Set<String> = [
        "AED", "AFN", "ALL", "AMD", "ANG", "AOA", "ARS", "AUD", "AWG", "AZN", "BAM", "BBD", "BDT",
        "BGN", "BHD", "BIF", "BMD", "BND", "BOB", "BRL", "BSD", "BTN", "BWP", "BYN", "BZD", "CAD",
        "CDF", "CHF", "CLP", "CNY", "COP", "CRC", "CUP", "CVE", "CZK", "DJF", "DKK", "DOP", "DZD",
        "EGP", "ERN", "ETB", "EUR", "FJD", "FKP", "GBP", "GEL", "GHS", "GIP", "GMD", "GNF", "GTQ",
        "GYD", "HKD", "HNL", "HTG", "HUF", "IDR", "ILS", "INR", "IQD", "IRR", "ISK", "JMD", "JOD",
        "JPY", "KES", "KGS", "KHR", "KMF", "KPW", "KRW", "KWD", "KYD", "KZT", "LAK", "LBP", "LKR",
        "LRD", "LSL", "LYD", "MAD", "MDL", "MGA", "MKD", "MMK", "MNT", "MOP", "MRU", "MUR", "MVR",
        "MWK", "MXN", "MYR", "MZN", "NAD", "NGN", "NIO", "NOK", "NPR", "NZD", "OMR", "PAB", "PEN",
        "PGK", "PHP", "PKR", "PLN", "PYG", "QAR", "RON", "RSD", "RUB", "RWF", "SAR", "SBD", "SCR",
        "SDG", "SEK", "SGD", "SHP", "SLE", "SOS", "SRD", "SSP", "STN", "SVC", "SYP", "SZL", "THB",
        "TJS", "TMT", "TND", "TOP", "TRY", "TTD", "TWD", "TZS", "UAH", "UGX", "USD", "UYU", "UZS",
        "VES", "VND", "VUV", "WST", "XAF", "XCD", "XCG", "XDR", "XOF", "XPF", "YER", "ZAR", "ZMW",
        "ZWG",
    ]
}
