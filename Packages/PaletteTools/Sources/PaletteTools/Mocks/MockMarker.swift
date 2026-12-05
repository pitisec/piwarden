import Foundation

/// Parameters of `$pesel`: birth (age or date) and sex. Nil fields mean the defaults.
public struct PeselOptions: Sendable, Hashable {
    public enum Birth: Sendable, Hashable {
        /// Inclusive age range on the day of generation; an exact age N is `N...N`.
        case age(ClosedRange<Int>)
        case date(year: Int, month: Int, day: Int)
    }

    public enum Sex: Sendable, Hashable { case female, male }

    /// Nil means age 18...80.
    public var birth: Birth?
    /// Nil means random.
    public var sex: Sex?

    public init(birth: Birth? = nil, sex: Sex? = nil) {
        self.birth = birth
        self.sex = sex
    }
}

/// A test-data marker typed in the palette, e.g. `$uuid` or `$int(2,5)`.
public enum MockMarker: Sendable, Hashable {
    case uuid
    case int(min: Int, max: Int)
    case string(length: Int)
    case date
    case time
    case dateTime
    case pesel(PeselOptions)
    case nip
    /// 9 digits, or 14 (a local unit's REGON: a valid 9-digit one, 4 more digits and a check digit).
    case regon(long: Bool)

    /// Allowed length range for `$string(n)`.
    static let stringLengths = 1...1000
    /// Allowed ages for `$pesel(n)` and `$pesel(a-b)`.
    static let peselAges = 0...150
    /// Allowed birth years for `$pesel(RRRR-MM-DD)` (the PESEL encoding covers 1800...2299).
    static let peselYears = 1800...2299

    /// Names as shown in the list, in list order.
    public static let names: [String] = [
        "uuid", "int", "string", "date", "time", "dateTime", "pesel", "nip", "regon",
    ]

    /// Default instance for a bare name (case-insensitive, without `$`), nil when unknown.
    public static func named(_ name: String) -> MockMarker? {
        switch name.lowercased() {
        case "uuid": .uuid
        case "int": .int(min: 0, max: 1000)
        case "string": .string(length: 12)
        case "date": .date
        case "time": .time
        case "datetime": .dateTime
        case "pesel": .pesel(PeselOptions())
        case "nip": .nip
        case "regon": .regon(long: false)
        default: nil
        }
    }

    /// Parses the whole text (trimmed): "$" + name + optional arguments, either "(args)" or
    /// whitespace followed by args. Arguments are separated by commas and/or whitespace.
    /// Nil when not a valid marker.
    public static func parse(_ text: String) -> MockMarker? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.first == "$" else { return nil }
        let body = trimmed.dropFirst()
        let name = body.prefix(while: { $0.isASCII && $0.isLetter })
        guard !name.isEmpty, let marker = named(String(name)) else { return nil }
        let rest = body.dropFirst(name.count)
        if rest.isEmpty { return marker }
        let arguments: [Substring]
        if rest.first == "(" {
            guard rest.last == ")", rest.count >= 2 else { return nil }
            arguments = pieces(rest.dropFirst().dropLast())
            guard !arguments.isEmpty else { return nil }
        } else if rest.first!.isWhitespace {
            arguments = pieces(rest)
            if arguments.isEmpty { return marker }
        } else {
            return nil
        }
        switch marker {
        case .int:
            let values = arguments.compactMap { Int($0) }
            guard arguments.count == 2, values.count == 2 else { return nil }
            return .int(min: Swift.min(values[0], values[1]), max: Swift.max(values[0], values[1]))
        case .string:
            guard arguments.count == 1, let length = Int(arguments[0]), stringLengths.contains(length) else {
                return nil
            }
            return .string(length: length)
        case .pesel:
            return peselOptions(arguments).map { .pesel($0) }
        case .regon:
            switch arguments.count == 1 ? arguments[0] : "" {
            case "9": return .regon(long: false)
            case "14": return .regon(long: true)
            default: return nil
            }
        default:
            return nil
        }
    }

    private static func pieces(_ text: Substring) -> [Substring] {
        text.split(whereSeparator: { $0 == "," || $0.isWhitespace })
    }

    /// Classifies `$pesel` arguments: `RRRR-MM-DD`, `a-b`, `n`, `k`/`m`. At most one birth and one sex.
    private static func peselOptions(_ arguments: [Substring]) -> PeselOptions? {
        var options = PeselOptions()
        for argument in arguments {
            switch argument.lowercased() {
            case "k", "m":
                guard options.sex == nil else { return nil }
                options.sex = argument.lowercased() == "k" ? .female : .male
            default:
                guard options.birth == nil, let birth = peselBirth(argument) else { return nil }
                options.birth = birth
            }
        }
        return options
    }

    private static func peselBirth(_ text: Substring) -> PeselOptions.Birth? {
        // A date may also be written with dots, and day first: 1990-05-12, 12-05-1990, 1990.05.12, 12.05.1990.
        if text.contains(".") {
            guard !text.contains("-") else { return nil }
            let parts = text.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3 else { return nil }
            return peselBirth(parts.joined(separator: "-")[...])
        }
        var parts = text.split(separator: "-", omittingEmptySubsequences: false)
        if parts.count == 3, parts[0].count == 2, parts[2].count == 4 { parts.reverse() }
        guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else {
            return nil
        }
        switch parts.count {
        case 1:
            guard let age = Int(parts[0]), peselAges.contains(age) else { return nil }
            return .age(age...age)
        case 2:
            guard let a = Int(parts[0]), let b = Int(parts[1]),
                  peselAges.contains(a), peselAges.contains(b) else { return nil }
            return .age(Swift.min(a, b)...Swift.max(a, b))
        case 3:
            guard parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
                  let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
                  peselYears.contains(year) else { return nil }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC")!
            guard DateComponents(year: year, month: month, day: day).isValidDate(in: calendar) else { return nil }
            return .date(year: year, month: month, day: day)
        default:
            return nil
        }
    }

    /// Canonical form for the subtitle, e.g. "$int(2,5)", "$string(12)", "$dateTime", "$pesel(20-30,k)".
    public var display: String {
        switch self {
        case .uuid: "$uuid"
        case let .int(min, max): "$int(\(min),\(max))"
        case let .string(length): "$string(\(length))"
        case .date: "$date"
        case .time: "$time"
        case .dateTime: "$dateTime"
        case let .pesel(options): Self.peselDisplay(options)
        case .nip: "$nip"
        case let .regon(long): long ? "$regon(14)" : "$regon"
        }
    }

    private static func peselDisplay(_ options: PeselOptions) -> String {
        var parts: [String] = []
        switch options.birth {
        case let .age(range)? where range.lowerBound == range.upperBound:
            parts.append(String(range.lowerBound))
        case let .age(range)?:
            parts.append("\(range.lowerBound)-\(range.upperBound)")
        case let .date(year, month, day)?:
            parts.append(pad(year, 4) + "-" + pad(month, 2) + "-" + pad(day, 2))
        case nil:
            break
        }
        switch options.sex {
        case .female?: parts.append("k")
        case .male?: parts.append("m")
        case nil: break
        }
        return parts.isEmpty ? "$pesel" : "$pesel(" + parts.joined(separator: ",") + ")"
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: Swift.max(width - text.count, 0)) + text
    }
}
