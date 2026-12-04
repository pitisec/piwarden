/// User-facing calculator preferences (how results are formatted, how bare angles are read).
public struct CalculatorSettings: Codable, Sendable, Equatable {
    public enum NumberFormat: String, Codable, Sendable, CaseIterable { case system, dot, comma }
    public enum AngleUnit: String, Codable, Sendable, CaseIterable { case degrees, radians }

    public var numberFormat: NumberFormat
    public var angleUnit: AngleUnit

    public static let `default` = CalculatorSettings()

    public init(numberFormat: NumberFormat = .system, angleUnit: AngleUnit = .degrees) {
        self.numberFormat = numberFormat
        self.angleUnit = angleUnit
    }

    private enum CodingKeys: String, CodingKey { case numberFormat, angleUnit }

    /// Per field: a missing or unknown value falls back to the default for that field only.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        numberFormat = (try? container.decodeIfPresent(NumberFormat.self, forKey: .numberFormat)) ?? .system
        angleUnit = (try? container.decodeIfPresent(AngleUnit.self, forKey: .angleUnit)) ?? .degrees
    }
}
