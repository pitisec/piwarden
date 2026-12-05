import Foundation
import Synchronization
import Testing
@testable import PaletteTools

/// Hands out a differently seeded generator on every draw.
private final class SeedCounter: Sendable {
    private let next = Mutex<UInt64>(1)
    func generator() -> any RandomNumberGenerator {
        SeededGenerator(seed: next.withLock { seed in
            defer { seed += 1 }
            return seed
        })
    }
}

@MainActor private func makeTool(_ clipboard: FakeClipboardText = FakeClipboardText(nil),
                      now: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> MocksTool {
    let seeds = SeedCounter()
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
    return MocksTool(access: clipboard, now: { now }, calendar: calendar, random: { seeds.generator() })
}

@MainActor private func rows(_ tool: MocksTool, _ text: String, prefix: String? = nil) async -> [ToolResult] {
    await tool.results(for: ToolQuery(prefix: prefix, text: text.trimmingCharacters(in: .whitespacesAndNewlines))).rows
}

@MainActor
struct MocksToolTests {
    @Test func identity() {
        let t = makeTool()
        #expect(t.id == "mocks")
        #expect(t.prefixes.isEmpty && t.answersWithoutPrefix)
        #expect(t.symbol == "dice")
        #expect(t.name == "Test Data")
    }

    @Test func fullMarkerGivesOneRow() async {
        let tool = makeTool()
        let section = await tool.results(for: ToolQuery(prefix: nil, text: "$uuid"))
        #expect(section.title == "Test Data")
        #expect(section.rows.count == 1)
        let r = section.rows[0]
        #expect(r.id == "$uuid")
        #expect(r.subtitle == "$uuid")
        #expect(r.symbol == "dice")
        #expect(r.returnTitle == "Copy")
        #expect(r.alternate?.title == "Draw Again")
        #expect(UUID(uuidString: r.title) != nil)
        #expect(r.title == r.title.lowercased())
    }

    @Test func markerWithParamsUsesCanonicalDisplay() async {
        let r = await rows(makeTool(), "$INT( 5 , 2 )")
        #expect(r.map(\.id) == ["$int(2,5)"])
        #expect(r.map(\.subtitle) == ["$int(2,5)"])
        #expect(["2", "3", "4", "5"].contains(r[0].title))
    }

    @Test func dollarAloneListsAllMarkersInOrder() async {
        let r = await rows(makeTool(), "$")
        #expect(r.map(\.subtitle) == [
            "$uuid", "$int(0,1000)", "$string(12)", "$date", "$time", "$dateTime", "$pesel", "$nip", "$regon",
        ])
    }

    @Test func partialNameNarrowsList() async {
        let tool = makeTool()
        #expect(await rows(tool, "$p").map(\.subtitle) == ["$pesel"])
        #expect(await rows(tool, "$D").map(\.subtitle) == ["$date", "$dateTime"])
        #expect(await rows(tool, "$uuidx").isEmpty)
        #expect(await rows(tool, "$int(a)").isEmpty)
        #expect(await rows(tool, "$in(").isEmpty)
    }

    @Test func peselWithOptionsGivesOneRow() async {
        let r = await rows(makeTool(), "$pesel 30 m")
        #expect(r.map(\.subtitle) == ["$pesel(30,m)"])
        #expect(r.map(\.id) == ["$pesel(30,m)"])
        #expect(MockGenerator.isValidPESEL(r.first?.title ?? ""))
    }

    @Test func spaceDoesNotOpenSuggestions() async {
        let tool = makeTool()
        #expect(await rows(tool, "$pesel x").isEmpty)
        #expect(await rows(tool, "$pe s").isEmpty)
        #expect(await tool.results(for: ToolQuery(prefix: nil, text: "$pesel ")).rows.map(\.subtitle) == ["$pesel"])
    }

    @Test func futureBirthDateGivesNoRow() async {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 12))!
        let tool = makeTool(now: now)
        #expect(await rows(tool, "$pesel(2027-01-01)").isEmpty)
        #expect(await rows(tool, "$pesel(2026-11-23)").count == 1)
    }

    @Test func ignoresPrefixedAndPlainQueries() async {
        let tool = makeTool()
        #expect(await rows(tool, "$uuid", prefix: "f").isEmpty)
        #expect(await rows(tool, "uuid").isEmpty)
        #expect(await rows(tool, "2+2").isEmpty)
    }

    @Test func valueIsStableWithinSessionAndNewAfter() async {
        let tool = makeTool()
        let first = await rows(tool, "$uuid")[0].title
        #expect(await rows(tool, "$uuid")[0].title == first)
        #expect(await rows(tool, "$u")[0].title == first)
        tool.sessionDidEnd()
        #expect(await rows(tool, "$uuid")[0].title != first)
    }

    @Test func sessionEndDispatchesThroughTheProtocol() async {
        let tool = makeTool()
        let first = await rows(tool, "$uuid")[0].title
        let erased: any PaletteTool = tool
        erased.sessionDidEnd()
        #expect(await rows(tool, "$uuid")[0].title != first)
    }

    @Test func returnCopiesValueAndCloses() async {
        let clipboard = FakeClipboardText(nil)
        let r = await rows(makeTool(clipboard), "$nip")[0]
        #expect(await r.perform?() == .dismiss(flash: "Copied"))
        #expect(clipboard.written == [r.title])
    }

    @Test func optionReturnDrawsOnlyThatValueAgain() async {
        let tool = makeTool()
        let before = await rows(tool, "$")
        let uuidRow = before.first { $0.id == "$uuid" }!
        #expect(await uuidRow.alternate?.perform() == .keepOpen)
        let after = await rows(tool, "$")
        let title = { (rows: [ToolResult], id: String) in rows.first { $0.id == id }?.title }
        #expect(title(after, "$uuid") != title(before, "$uuid"))
        #expect(title(after, "$int(0,1000)") == title(before, "$int(0,1000)"))
        #expect(title(after, "$pesel") == title(before, "$pesel"))
    }

    @Test func defaultCalendarIsGregorianInTheCurrentTimeZone() {
        #expect(MocksTool.defaultCalendar.identifier == .gregorian)
        #expect(MocksTool.defaultCalendar.timeZone == .current)
    }
}

/// The syntax note under the field: once the typed name is a marker, whatever follows it.
@MainActor
struct MocksToolNoteTests {
    private func note(_ text: String) async -> String? {
        await makeTool().results(for: ToolQuery(prefix: nil, text: text)).note
    }

    @Test func aMarkerNameShowsItsSyntax() async {
        let pesel = await note("$pesel")
        #expect(pesel?.contains("$pesel") == true)
        #expect(pesel?.contains("1990-05-12") == true)
        #expect(await note("$int")?.contains("$int(min,max)") == true)
        #expect(await note("$string")?.contains("$string(n)") == true)
        #expect(await note("$uuid") != nil)
    }

    @Test func theNameIsMatchedWithoutCaseAndWithItsOptions() async {
        let bare = await note("$pesel")
        #expect(await note("$PESEL 30 m") == bare)
        #expect(await note("$pesel(20-30,k)") == bare)
        #expect(await note("$dateTime") == (await note("$datetime")))
    }

    @Test func optionsThatDontParseYetStillShowIt() async {
        let section = await makeTool().results(for: ToolQuery(prefix: nil, text: "$pesel 30 x"))
        #expect(section.rows.isEmpty)
        #expect(section.note == (await note("$pesel")))
    }

    @Test func noNoteWithoutAWholeName() async {
        #expect(await note("$") == nil)
        #expect(await note("$pe") == nil)
        #expect(await note("$peselx") == nil)
        #expect(await note("pesel") == nil)
        #expect(await makeTool().results(for: ToolQuery(prefix: "clip", text: "$pesel")).note == nil)
    }

    @Test func everyMarkerHasOne() {
        for name in MockMarker.names {
            #expect(!MocksTool.syntax(of: name).isEmpty, "\(name)")
        }
    }
}
