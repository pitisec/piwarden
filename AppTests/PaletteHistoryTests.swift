import XCTest

@MainActor
final class PaletteHistoryTests: XCTestCase {
    private func e(_ text: String, _ tokens: [String] = []) -> PaletteHistoryEntry { PaletteHistoryEntry(tokens: tokens, text: text) }
    private let empty = PaletteHistoryEntry(text: "")

    func testRecordPutsNewestFirstTrimmedWithoutRepeats() {
        var saved: [[PaletteHistoryEntry]] = []
        let history = PaletteQueryHistory(entries: [e("b"), e("a")]) { saved.append($0) }
        history.record(e("  a "))
        XCTAssertEqual(history.entries, [e("a"), e("b")])
        history.record(e("   "))
        history.record(e("a"))
        XCTAssertEqual(history.entries, [e("a"), e("b")])
        XCTAssertEqual(saved, [[e("a"), e("b")]])
    }

    func testChipsAreKeptApartFromText() {
        let history = PaletteQueryHistory()
        history.record(e("git", ["#Work"]))
        history.record(e("git"))
        XCTAssertEqual(history.entries, [e("git"), e("git", ["#Work"])])
        history.record(e("", [">"]))
        XCTAssertEqual(history.entries.first, e("", [">"]))
    }

    func testInitCleansAndCaps() {
        let many = (0..<60).map { e("q\($0)") }
        XCTAssertEqual(PaletteQueryHistory(entries: many).entries.count, PaletteQueryHistory.maxEntries)
        XCTAssertEqual(PaletteQueryHistory(entries: [e(" x "), e(""), e("x"), e("y")]).entries, [e("x"), e("y")])
        let history = PaletteQueryHistory(entries: many)
        history.record(e("new"))
        XCTAssertEqual(history.entries.count, 50)
        XCTAssertEqual(history.entries.first, e("new"))
    }

    func testClearSkipsTheClosingTextForgetDoesNot() {
        var saved: [[PaletteHistoryEntry]] = []
        let history = PaletteQueryHistory(entries: [e("a")]) { saved.append($0) }
        history.clear()
        XCTAssertEqual(history.entries, [])
        history.record(e("clear palette history"))
        XCTAssertEqual(history.entries, [])
        history.record(e("c"))
        XCTAssertEqual(history.entries, [e("c")])
        history.forget()
        history.record(e("d"))
        XCTAssertEqual(history.entries, [e("d")])
        XCTAssertEqual(saved, [[], [e("c")], [], [e("d")]])
    }

    func testUpRecallsFromAnEmptyFieldAndGoesBack() {
        let list = [e("12 usd in pln"), e("github", ["#Work"]), e("safari")]
        var recall = PaletteHistoryRecall()
        XCTAssertEqual(recall.previous(list, showing: empty), list[0])
        XCTAssertEqual(recall.previous(list, showing: list[0]), list[1])
        XCTAssertEqual(recall.previous(list, showing: list[1]), list[2])
        XCTAssertEqual(recall.previous(list, showing: list[2]), list[2]) // the oldest stays
    }

    func testDownGoesToNewerThenEmpties() {
        let list = [e("a"), e("b")]
        var recall = PaletteHistoryRecall()
        _ = recall.previous(list, showing: empty)
        XCTAssertEqual(recall.previous(list, showing: e("a")), e("b"))
        XCTAssertEqual(recall.next(list, showing: e("b")), e("a"))
        XCTAssertEqual(recall.next(list, showing: e("a")), empty)
        XCTAssertFalse(recall.isBrowsing)
        XCTAssertNil(recall.next(list, showing: empty))
    }

    func testTypingLeavesTheHistory() {
        let list = [e("a"), e("b")]
        var recall = PaletteHistoryRecall()
        _ = recall.previous(list, showing: empty)
        recall.fieldChanged(list, to: e("ax"))
        XCTAssertFalse(recall.isBrowsing)
        XCTAssertNil(recall.previous(list, showing: e("ax")))
        XCTAssertNil(recall.next(list, showing: e("ax")))
    }

    func testARecalledEntryKeepsBrowsing() {
        let list = [e("git", ["#Work"])]
        var recall = PaletteHistoryRecall()
        _ = recall.previous(list, showing: empty)
        recall.fieldChanged(list, to: e("git", ["#Work"]))
        XCTAssertTrue(recall.isBrowsing)
    }

    func testNoRecallWithTextChipsOrWithoutHistory() {
        var recall = PaletteHistoryRecall()
        XCTAssertNil(recall.previous([], showing: empty))
        XCTAssertNil(recall.previous([e("a")], showing: e("x")))
        XCTAssertNil(recall.previous([e("a")], showing: e("", ["#Work"])))
        XCTAssertNil(recall.next([e("a")], showing: e("x")))
    }

    func testAfterTheResultsTookOverOnlyOptionGoesThroughTheHistory() {
        let list = [e("a"), e("b"), e("c")]
        var recall = PaletteHistoryRecall()
        _ = recall.previous(list, showing: empty)
        _ = recall.previous(list, showing: e("a"))
        recall.endBrowsing()
        XCTAssertNil(recall.previous(list, showing: e("b")))
        XCTAssertNil(recall.next(list, showing: e("b")))
        XCTAssertEqual(recall.next(list, showing: e("b"), always: true), e("a"))
        XCTAssertTrue(recall.isBrowsing)
    }

    func testOptionUpRecallsWhateverTheField() {
        let list = [e("a"), e("b")]
        var recall = PaletteHistoryRecall()
        XCTAssertNil(recall.previous(list, showing: e("xyz")))
        XCTAssertEqual(recall.previous(list, showing: e("xyz"), always: true), e("a"))
        XCTAssertEqual(recall.previous(list, showing: e("a"), always: true), e("b"))
    }
}
