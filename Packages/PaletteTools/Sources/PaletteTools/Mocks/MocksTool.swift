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
        if let marker = MockMarker.parse(text) {
            guard MockGenerator.accepts(marker, now: now(), calendar: calendar) else { return ToolSection(title: title, rows: []) }
            return ToolSection(title: title, rows: [row(for: marker)])
        }
        let typed = text.dropFirst().lowercased()
        // Only a bare name opens the suggestion list; parameters that did not parse give nothing.
        guard !typed.contains(where: { $0 == "(" || $0.isWhitespace }) else { return ToolSection(title: title, rows: []) }
        let rows = MockMarker.names
            .filter { $0.lowercased().hasPrefix(typed) }
            .compactMap(MockMarker.named)
            .map(row(for:))
        return ToolSection(title: title, rows: rows)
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
