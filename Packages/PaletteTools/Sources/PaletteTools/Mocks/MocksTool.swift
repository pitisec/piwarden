import Foundation
import Synchronization

/// Test data: text typed in Tools without a prefix that starts with `$` (`$uuid`, `$int(2,5)`, `$pesel 30 m`; a bare
/// `$` or the start of a name lists the markers) gives a generated value per marker. A value stays the same until the
/// palette closes or it is drawn again. Return copies it, Option-Return draws it again. From nextsol's `MocksProvider`.
public struct MocksTool: PaletteTool {
    public let id = "mocks"
    public let prefixes: [String] = []
    public let answersWithoutPrefix = true
    public let symbol = "dice"
    public var name: String { String(localized: "Test Data", bundle: .module) }
    public var summary: String { String(localized: "Type $ and a marker, like $uuid, $int(2,5) or $pesel 30 m", bundle: .module) }

    private let access: any ClipboardTextAccess
    private let now: @Sendable () -> Date
    private let calendar: Calendar
    private let random: @Sendable () -> any RandomNumberGenerator
    private let values = Values()

    /// The Gregorian calendar in the current time zone; the generated dates and PESEL numbers need it whatever
    /// calendar the system is set to.
    public static var defaultCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    /// - Parameters:
    ///   - now: Read whenever a value is generated.
    ///   - random: Returns a fresh generator for every value drawn.
    public init(access: any ClipboardTextAccess,
                now: @escaping @Sendable () -> Date = Date.init,
                calendar: Calendar = MocksTool.defaultCalendar,
                random: @escaping @Sendable () -> any RandomNumberGenerator = { SystemRandomNumberGenerator() }) {
        self.access = access
        self.now = now
        self.calendar = calendar
        self.random = random
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let title = String(localized: "Test Data", bundle: .module)
        guard query.prefix == nil else { return ToolSection(title: title, rows: []) }
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.first == "$" else { return ToolSection(title: title, rows: []) }
        // Once the name is whole, how to write it shows under the field, also while its options are half typed.
        let note = Self.typedName(text).map(Self.syntax(of:))
        if let marker = MockMarker.parse(text) {
            guard MockGenerator.accepts(marker, now: now(), calendar: calendar) else {
                return ToolSection(title: title, rows: [], note: note)
            }
            return ToolSection(title: title, rows: [row(for: marker)], note: note)
        }
        let typed = text.dropFirst().lowercased()
        // Only a bare name opens the suggestion list; parameters that did not parse give nothing.
        guard !typed.contains(where: { $0 == "(" || $0.isWhitespace }) else { return ToolSection(title: title, rows: [], note: note) }
        let rows = MockMarker.names
            .filter { $0.lowercased().hasPrefix(typed) }
            .compactMap(MockMarker.named)
            .map(row(for:))
        return ToolSection(title: title, rows: rows, note: note)
    }

    /// The marker's name as listed (`dateTime`) when `text` is `$` and a whole name, alone or followed by options.
    static func typedName(_ text: String) -> String? {
        guard text.first == "$" else { return nil }
        let name = text.dropFirst().prefix(while: { $0.isASCII && $0.isLetter }).lowercased()
        return MockMarker.names.first { $0.lowercased() == name }
    }

    /// How to write a marker and what its options are, for the note under the field.
    static func syntax(of name: String) -> String {
        switch name {
        case "uuid": String(localized: "$uuid: a random UUID (version 4). No options.", bundle: .module)
        case "int": String(localized: "$int(min,max) or $int min max: a whole number from min to max. Without them: 0 to 1000.", bundle: .module)
        case "string": String(localized: "$string(n) or $string n: n random letters and digits, n from 1 to 1000. Without it: 12.", bundle: .module)
        case "date": String(localized: "$date: a date within 5 years of today, as YYYY-MM-DD. No options.", bundle: .module)
        case "time": String(localized: "$time: a random time of day, as HH:MM:SS. No options.", bundle: .module)
        case "dateTime": String(localized: "$dateTime: a date within 5 years of today and a time, as YYYY-MM-DDTHH:MM:SS. No options.", bundle: .module)
        case "pesel": String(localized: "$pesel(options) or $pesel options: a valid PESEL. Options, in any order: an age (30), an age range (20-30) or a birth date (1990-05-12, 12-05-1990, 1990.05.12 or 12.05.1990), and k for a woman or m for a man. For example: $pesel 30 m", bundle: .module)
        case "nip": String(localized: "$nip: a valid NIP (Polish tax number), 10 digits. No options.", bundle: .module)
        case "regon": String(localized: "$regon or $regon 14: a valid REGON, 9 digits, or with 14 the long REGON of a local unit.", bundle: .module)
        default: ""
        }
    }

    /// Forgets every value, so the next session draws new ones.
    public func sessionDidEnd() {
        values.removeAll()
    }

    private func row(for marker: MockMarker) -> ToolResult {
        let value = values.value(for: marker, draw: draw)
        let access = access
        let values = values
        let draw = draw
        return ToolResult(
            id: marker.display, title: value, subtitle: marker.display, symbol: symbol,
            returnTitle: String(localized: "Copy", bundle: .module),
            alternate: ToolAction(title: String(localized: "Draw Again", bundle: .module)) {
                values.redraw(marker, draw: draw)
                return .keepOpen
            },
            perform: {
                access.write(value)
                return .dismiss(flash: String(localized: "Copied", bundle: .module))
            })
    }

    private var draw: @Sendable (MockMarker) -> String {
        let now = now
        let calendar = calendar
        let random = random
        return { marker in
            var rng = random()
            return MockGenerator.value(for: marker, now: now(), calendar: calendar, using: &rng)
        }
    }

    /// The values of the current session, shared by every copy of the tool.
    private final class Values: Sendable {
        private let map = Mutex<[MockMarker: String]>([:])

        func value(for marker: MockMarker, draw: (MockMarker) -> String) -> String {
            map.withLock { map in
                if let value = map[marker] { return value }
                let value = draw(marker)
                map[marker] = value
                return value
            }
        }

        func redraw(_ marker: MockMarker, draw: (MockMarker) -> String) {
            map.withLock { $0[marker] = draw(marker) }
        }

        func removeAll() {
            map.withLock { $0.removeAll() }
        }
    }
}
