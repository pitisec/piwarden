import Foundation
import Testing
@testable import PaletteTools

@Suite struct MockGeneratorTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 2026-11-23 12:00 UTC.
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 12))!

    private func samples(_ marker: MockMarker, count: Int = 1000, seed: UInt64 = 42,
                         now: Date = MockGeneratorTests.now) -> [String] {
        var rng = SeededGenerator(seed: seed)
        return (0..<count).map { _ in
            MockGenerator.value(for: marker, now: now, calendar: Self.calendar, using: &rng)
        }
    }

    /// Decoded PESEL: birth day (start of day, UTC), encoded month digits and the sex digit.
    private struct DecodedPESEL {
        var birth: Date
        var encodedMonth: Int
        var sexDigit: Int
    }

    private func decodePESEL(_ value: String) throws -> DecodedPESEL {
        let digits = value.compactMap(\.wholeNumberValue)
        try #require(digits.count == 11, "\(value)")
        let yy = digits[0] * 10 + digits[1]
        let mm = digits[2] * 10 + digits[3]
        let dd = digits[4] * 10 + digits[5]
        let (century, month): (Int, Int) = switch mm {
        case 81...92: (1800, mm - 80)
        case 1...12: (1900, mm)
        case 21...32: (2000, mm - 20)
        default: (0, 0)
        }
        try #require(century != 0, "\(value)")
        let birth = try #require(Self.calendar.date(from: DateComponents(year: century + yy, month: month, day: dd)))
        return DecodedPESEL(birth: birth, encodedMonth: mm, sexDigit: digits[9])
    }

    private func age(_ birth: Date, on now: Date = MockGeneratorTests.now) throws -> Int {
        try #require(Self.calendar.dateComponents([.year], from: birth, to: now).year)
    }

    private func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private func isDigits(_ text: String, count: Int) -> Bool {
        text.count == count && text.allSatisfy { $0.isASCII && $0.isNumber }
    }

    @Test func isDeterministicForSeed() {
        #expect(samples(.uuid, count: 5) == samples(.uuid, count: 5))
        #expect(samples(.pesel(.init()), count: 5) == samples(.pesel(.init()), count: 5))
        #expect(samples(.uuid, count: 5) != samples(.uuid, count: 5, seed: 7))
    }

    @Test func uuidIsLowercaseV4() {
        for value in samples(.uuid) {
            #expect(UUID(uuidString: value) != nil, "\(value)")
            #expect(value == value.lowercased(), "\(value)")
            #expect(Array(value)[14] == "4", "\(value)")
            #expect("89ab".contains(Array(value)[19]), "\(value)")
        }
    }

    @Test func intStaysInClosedRange() {
        let values = samples(.int(min: 2, max: 5)).map { Int($0) }
        #expect(values.allSatisfy { $0 != nil && (2...5).contains($0!) })
        #expect(Set(values.compactMap { $0 }) == [2, 3, 4, 5])
        let negative = samples(.int(min: -5, max: -1)).compactMap { Int($0) }
        #expect(negative.count == 1000 && negative.allSatisfy { (-5 ... -1).contains($0) })
        let full = samples(.int(min: Int.min, max: Int.max), count: 10)
        #expect(full.allSatisfy { Int($0) != nil })
        #expect(samples(.int(min: 7, max: 7), count: 3) == ["7", "7", "7"])
    }

    @Test func stringHasLengthAndAlphabet() {
        for value in samples(.string(length: 12)) {
            #expect(matches(value, "^[A-Za-z0-9]{12}$"), "\(value)")
        }
        let long = samples(.string(length: 1000), count: 3)
        #expect(long.allSatisfy { matches($0, "^[A-Za-z0-9]{1000}$") })
    }

    @Test func dateTimeFormats() throws {
        let earliest = Self.calendar.date(byAdding: .year, value: -5, to: Self.calendar.startOfDay(for: Self.now))!
        let latest = Self.calendar.date(byAdding: .year, value: 5, to: Self.calendar.startOfDay(for: Self.now))!
        for value in samples(.date) {
            #expect(matches(value, #"^\d{4}-\d{2}-\d{2}$"#), "\(value)")
            let parts = value.split(separator: "-").compactMap { Int($0) }
            try #require(parts.count == 3)
            let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
            #expect(components.isValidDate(in: Self.calendar), "\(value)")
            let day = try #require(Self.calendar.date(from: components))
            #expect(day >= earliest && day <= latest, "\(value)")
        }
        for value in samples(.time) {
            #expect(matches(value, #"^([01]\d|2[0-3]):[0-5]\d:[0-5]\d$"#), "\(value)")
        }
        for value in samples(.dateTime) {
            #expect(matches(value, #"^\d{4}-\d{2}-\d{2}T([01]\d|2[0-3]):[0-5]\d:[0-5]\d$"#), "\(value)")
        }
    }

    @Test func peselIsValidAndAdult() throws {
        var parities = Set<Int>()
        for value in samples(.pesel(.init())) {
            #expect(isDigits(value, count: 11), "\(value)")
            #expect(MockGenerator.isValidPESEL(value), "\(value)")
            let decoded = try decodePESEL(value)
            let age = try age(decoded.birth)
            #expect((18...80).contains(age), "\(value) age \(age)")
            parities.insert(decoded.sexDigit % 2)
        }
        #expect(parities == [0, 1])
    }

    @Test func peselExactAgeHoldsAroundBirthdays() throws {
        let dayBefore = Self.calendar.date(byAdding: .day, value: -1, to: Self.now)!
        for now in [Self.now, dayBefore] {
            for value in samples(.pesel(.init(birth: .age(30...30))), now: now) {
                #expect(MockGenerator.isValidPESEL(value), "\(value)")
                let decoded = try decodePESEL(value)
                #expect(try age(decoded.birth, on: now) == 30, "\(value) on \(now)")
            }
        }
    }

    @Test func peselAgeRangeAndSex() throws {
        for (sex, parity) in [(PeselOptions.Sex.female, 0), (.male, 1)] {
            var ages = Set<Int>()
            for value in samples(.pesel(.init(birth: .age(20...30), sex: sex))) {
                #expect(MockGenerator.isValidPESEL(value), "\(value)")
                let decoded = try decodePESEL(value)
                let age = try age(decoded.birth)
                #expect((20...30).contains(age), "\(value) age \(age)")
                #expect(decoded.sexDigit % 2 == parity, "\(value)")
                ages.insert(age)
            }
            #expect(ages.contains(20) && ages.contains(30), "\(ages.sorted())")
        }
    }

    @Test func peselNewbornAndOldest() throws {
        for value in samples(.pesel(.init(birth: .age(0...0)))) {
            #expect(MockGenerator.isValidPESEL(value), "\(value)")
            let decoded = try decodePESEL(value)
            #expect(decoded.birth <= Self.now, "\(value)")
            #expect(try age(decoded.birth) == 0, "\(value)")
        }
        for value in samples(.pesel(.init(birth: .age(150...150)))) {
            #expect(MockGenerator.isValidPESEL(value), "\(value)")
            let decoded = try decodePESEL(value)
            #expect(try age(decoded.birth) == 150, "\(value)")
            #expect((81...92).contains(decoded.encodedMonth), "\(value)")
        }
    }

    @Test func peselExactDate() throws {
        // YYMMDD with the month + 20 for 2000...2099.
        for (year, month, day, prefix) in [(2000, 1, 1, "002101"), (2000, 2, 29, "002229")] {
            let expected = try #require(Self.calendar.date(from: DateComponents(year: year, month: month, day: day)))
            for value in samples(.pesel(.init(birth: .date(year: year, month: month, day: day)))) {
                #expect(value.hasPrefix(prefix), "\(value)")
                #expect(MockGenerator.isValidPESEL(value), "\(value)")
                #expect(try decodePESEL(value).birth == expected, "\(value)")
            }
        }
    }

    @Test func acceptsRejectsFutureBirthDate() {
        let utc = Self.calendar
        let now = Self.now
        #expect(MockGenerator.accepts(.pesel(.init(birth: .date(year: 2027, month: 1, day: 1))),
                                      now: now, calendar: utc) == false)
        #expect(MockGenerator.accepts(.pesel(.init(birth: .date(year: 2026, month: 11, day: 24))),
                                      now: now, calendar: utc) == false)
        #expect(MockGenerator.accepts(.pesel(.init(birth: .date(year: 2026, month: 11, day: 23))),
                                      now: now, calendar: utc))
        #expect(MockGenerator.accepts(.pesel(.init(birth: .age(150...150))), now: now, calendar: utc))
        #expect(MockGenerator.accepts(.pesel(.init()), now: now, calendar: utc))
        #expect(MockGenerator.accepts(.uuid, now: now, calendar: utc))
    }

    @Test func nipAndRegonAreValid() {
        for value in samples(.nip) {
            #expect(isDigits(value, count: 10), "\(value)")
            #expect(value.first != "0", "\(value)")
            #expect(MockGenerator.isValidNIP(value), "\(value)")
        }
        for value in samples(.regon(long: false)) {
            #expect(isDigits(value, count: 9), "\(value)")
            #expect(MockGenerator.isValidREGON(value), "\(value)")
        }
        for value in samples(.regon(long: true)) {
            #expect(isDigits(value, count: 14), "\(value)")
            #expect(MockGenerator.isValidREGON(value), "\(value)")
            #expect(MockGenerator.isValidREGON(String(value.prefix(9))), "\(value)")
        }
    }

    @Test func validatorsRejectKnownBad() {
        #expect(MockGenerator.isValidPESEL("44051401359"))
        #expect(!MockGenerator.isValidPESEL("44051401358"))
        #expect(!MockGenerator.isValidPESEL("4405140135"))
        #expect(!MockGenerator.isValidPESEL("4405140135a"))
        #expect(MockGenerator.isValidNIP("1234563218"))
        #expect(!MockGenerator.isValidNIP("1234563219"))
        #expect(!MockGenerator.isValidNIP("123456321"))
        #expect(MockGenerator.isValidREGON("123456785"))
        #expect(!MockGenerator.isValidREGON("123456786"))
        #expect(MockGenerator.isValidREGON("12345678500010"))
        #expect(!MockGenerator.isValidREGON("12345678500011"))
        #expect(!MockGenerator.isValidREGON("12345678600010")) // the first nine are no REGON
        #expect(!MockGenerator.isValidREGON("１２３４５６７８５"))
    }

    @Test func worksWithExistentialGenerator() {
        var rng: any RandomNumberGenerator = SeededGenerator(seed: 1)
        let value = MockGenerator.value(for: .nip, now: Self.now, calendar: Self.calendar, using: &rng)
        #expect(MockGenerator.isValidNIP(value))
    }
}
