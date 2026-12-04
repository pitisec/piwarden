/// User-facing currency preferences.
public struct CurrencySettings: Codable, Sendable, Equatable {
    /// Uppercased ISO code a conversion goes to when the text names no target (`12 usd`).
    public var defaultTarget: String

    public static let `default` = CurrencySettings()

    /// A value that is not three ASCII letters falls back to PLN, like the decoder.
    public init(defaultTarget: String = "PLN") {
        self.defaultTarget = Self.isCode(defaultTarget) ? defaultTarget.uppercased() : "PLN"
    }

    static func isCode(_ value: String) -> Bool {
        value.count == 3 && value.allSatisfy { $0.isASCII && $0.isLetter }
    }

    private enum CodingKeys: String, CodingKey { case defaultTarget }

    /// Per field: a missing or undecodable value, or one that is not three ASCII letters, falls
    /// back to the default; a valid code is uppercased.
    public init(from decoder: Decoder) throws {
        let defaults = CurrencySettings()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try? container.decodeIfPresent(String.self, forKey: .defaultTarget),
           Self.isCode(value) {
            defaultTarget = value.uppercased()
        } else {
            defaultTarget = defaults.defaultTarget
        }
    }
}
