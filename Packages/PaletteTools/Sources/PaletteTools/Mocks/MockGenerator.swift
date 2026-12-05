import Foundation

/// Generates test values for `MockMarker`s. Randomness and "now" are injected for reproducible tests.
public enum MockGenerator {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
    private static let peselWeights = [1, 3, 7, 9, 1, 3, 7, 9, 1, 3]
    private static let nipWeights = [6, 5, 7, 2, 3, 4, 5, 6, 7]
    private static let regonWeights = [8, 9, 2, 3, 4, 5, 6, 7]
    private static let longRegonWeights = [2, 4, 8, 5, 0, 9, 7, 3, 6, 1, 2, 4, 8]

    /// `calendar` should be Gregorian with a fixed time zone; dates and times are built from its components.
    public static func value(for marker: MockMarker, now: Date, calendar: Calendar,
                             using rng: inout some RandomNumberGenerator) -> String {
        switch marker {
        case .uuid:
            return uuid(using: &rng)
        case let .int(min, max):
            return String(Int.random(in: Swift.min(min, max)...Swift.max(min, max), using: &rng))
        case let .string(length):
            return String((0..<Swift.max(length, 0)).map { _ in alphabet.randomElement(using: &rng)! })
        case .date:
            return formatDate(randomDay(within: 5, of: now, calendar: calendar, using: &rng), calendar: calendar)
        case .time:
            return formatTime(secondOfDay: Int.random(in: 0..<86_400, using: &rng))
        case .dateTime:
            let day = randomDay(within: 5, of: now, calendar: calendar, using: &rng)
            return formatDate(day, calendar: calendar) + "T"
                + formatTime(secondOfDay: Int.random(in: 0..<86_400, using: &rng))
        case let .pesel(options):
            return pesel(options, now: now, calendar: calendar, using: &rng)
        case .nip:
            return nip(using: &rng)
        case let .regon(long):
            return long ? longRegon(using: &rng) : regon(using: &rng)
        }
    }

    /// False when the marker cannot be generated on `now` (a PESEL birth date after today).
    public static func accepts(_ marker: MockMarker, now: Date, calendar: Calendar) -> Bool {
        guard case let .pesel(options) = marker, case let .date(year, month, day)? = options.birth else {
            return true
        }
        guard let birth = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            return false
        }
        return birth <= calendar.startOfDay(for: now)
    }

    public static func isValidPESEL(_ s: String) -> Bool {
        guard let digits = asciiDigits(s, count: 11) else { return false }
        guard checksum(digits.prefix(10), weights: peselWeights, modulo: 10) == (10 - digits[10]) % 10 else {
            return false
        }
        guard let date = peselBirthDate(digits) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return date.isValidDate(in: calendar)
    }

    public static func isValidNIP(_ s: String) -> Bool {
        guard let digits = asciiDigits(s, count: 10) else { return false }
        let c = checksum(digits.prefix(9), weights: nipWeights, modulo: 11)
        return c != 10 && c == digits[9]
    }

    /// A 9-digit REGON, or a 14-digit one whose first nine are a valid REGON too.
    public static func isValidREGON(_ s: String) -> Bool {
        if let digits = asciiDigits(s, count: 14) {
            return isValidREGON(String(s.prefix(9)))
                && checksum(digits.prefix(13), weights: longRegonWeights, modulo: 11) % 10 == digits[13]
        }
        guard let digits = asciiDigits(s, count: 9) else { return false }
        return checksum(digits.prefix(8), weights: regonWeights, modulo: 11) % 10 == digits[8]
    }

    // MARK: - Generators

    private static func uuid(using rng: inout some RandomNumberGenerator) -> String {
        var bytes = (0..<16).map { _ in UInt8.random(in: .min ... .max, using: &rng) }
        bytes[6] = (bytes[6] & 0x0F) | 0x40 // version 4
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // RFC 4122 variant
        let hex = bytes.map { byte in
            let text = String(byte, radix: 16)
            return text.count == 1 ? "0" + text : text
        }
        return [hex[0..<4], hex[4..<6], hex[6..<8], hex[8..<10], hex[10..<16]]
            .map { $0.joined() }
            .joined(separator: "-")
    }

    private static func pesel(_ options: PeselOptions, now: Date, calendar: Calendar,
                              using rng: inout some RandomNumberGenerator) -> String {
        let birth: DateComponents
        switch options.birth ?? .age(18...80) {
        case let .date(year, month, day):
            birth = DateComponents(year: year, month: month, day: day)
        case let .age(ages):
            // Age a...b on `now`: born after (today - (b+1)y) and no later than (today - a y).
            let today = calendar.startOfDay(for: now)
            let oldest = calendar.date(byAdding: DateComponents(year: -(ages.upperBound + 1), day: 1), to: today)!
            let youngest = calendar.date(byAdding: .year, value: -ages.lowerBound, to: today)!
            birth = calendar.dateComponents([.year, .month, .day],
                                            from: randomDay(from: oldest, to: youngest, calendar: calendar, using: &rng))
        }
        let year = birth.year!
        let monthOffset = switch year {
        case ..<1900: 80
        case 1900..<2000: 0
        case 2000..<2100: 20
        case 2100..<2200: 40
        default: 60
        }
        let month = birth.month! + monthOffset
        var digits = [(year % 100) / 10, year % 10, month / 10, month % 10, birth.day! / 10, birth.day! % 10]
        digits += (0..<3).map { _ in Int.random(in: 0...9, using: &rng) } // serial ZZZ
        let random = Int.random(in: 0...9, using: &rng)
        let sexDigit = switch options.sex { // sex digit X: even female, odd male
        case nil: random
        case .female?: random / 2 * 2
        case .male?: random / 2 * 2 + 1
        }
        digits.append(sexDigit)
        digits.append((10 - checksum(digits[...], weights: peselWeights, modulo: 10)) % 10)
        return digits.map(String.init).joined()
    }

    private static func nip(using rng: inout some RandomNumberGenerator) -> String {
        while true {
            var digits = [Int.random(in: 1...9, using: &rng)]
            digits += (0..<8).map { _ in Int.random(in: 0...9, using: &rng) }
            let c = checksum(digits[...], weights: nipWeights, modulo: 11)
            if c == 10 { continue }
            return (digits + [c]).map(String.init).joined()
        }
    }

    /// A valid 9-digit REGON, 4 more digits and the check digit of all 13.
    private static func longRegon(using rng: inout some RandomNumberGenerator) -> String {
        let base = regon(using: &rng).compactMap(\.wholeNumberValue)
        let digits = base + (0..<4).map { _ in Int.random(in: 0...9, using: &rng) }
        let c = checksum(digits[...], weights: longRegonWeights, modulo: 11) % 10
        return (digits + [c]).map(String.init).joined()
    }

    private static func regon(using rng: inout some RandomNumberGenerator) -> String {
        let digits = (0..<8).map { _ in Int.random(in: 0...9, using: &rng) }
        let c = checksum(digits[...], weights: regonWeights, modulo: 11) % 10
        return (digits + [c]).map(String.init).joined()
    }

    // MARK: - Helpers

    private static func randomDay(within years: Int, of now: Date, calendar: Calendar,
                                  using rng: inout some RandomNumberGenerator) -> Date {
        let today = calendar.startOfDay(for: now)
        return randomDay(from: calendar.date(byAdding: .year, value: -years, to: today)!,
                         to: calendar.date(byAdding: .year, value: years, to: today)!,
                         calendar: calendar, using: &rng)
    }

    /// Random day in the closed range of days `start...end` (both at start of day).
    private static func randomDay(from start: Date, to end: Date, calendar: Calendar,
                                  using rng: inout some RandomNumberGenerator) -> Date {
        let span = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        let offset = Int.random(in: 0...Swift.max(span, 0), using: &rng)
        return calendar.date(byAdding: .day, value: offset, to: start)!
    }

    private static func formatDate(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return pad(parts.year!, 4) + "-" + pad(parts.month!, 2) + "-" + pad(parts.day!, 2)
    }

    private static func formatTime(secondOfDay: Int) -> String {
        pad(secondOfDay / 3600, 2) + ":" + pad(secondOfDay / 60 % 60, 2) + ":" + pad(secondOfDay % 60, 2)
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: Swift.max(width - text.count, 0)) + text
    }

    private static func checksum(_ digits: ArraySlice<Int>, weights: [Int], modulo: Int) -> Int {
        zip(digits, weights).reduce(0) { $0 + $1.0 * $1.1 } % modulo
    }

    private static func asciiDigits(_ s: String, count: Int) -> [Int]? {
        let digits = s.unicodeScalars.compactMap { scalar -> Int? in
            ("0"..."9").contains(scalar) ? Int(scalar.value - 48) : nil
        }
        return digits.count == count && s.unicodeScalars.count == count ? digits : nil
    }

    private static func peselBirthDate(_ digits: [Int]) -> DateComponents? {
        let yy = digits[0] * 10 + digits[1]
        let encodedMonth = digits[2] * 10 + digits[3]
        let century: Int
        switch encodedMonth / 20 {
        case 4: century = 1800
        case 0: century = 1900
        case 1: century = 2000
        case 2: century = 2100
        case 3: century = 2200
        default: return nil
        }
        let month = encodedMonth % 20
        guard (1...12).contains(month) else { return nil }
        return DateComponents(year: century + yy, month: month, day: digits[4] * 10 + digits[5])
    }
}
