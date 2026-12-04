import Foundation
import Testing
@testable import PaletteTools

private let us = CalculatorFormat.Separators(decimal: ".", grouping: ",")
private let pl = CalculatorFormat.Separators(decimal: ",", grouping: " ")
private let copied = ToolOutcome.dismiss(flash: "Copied")

@MainActor private func tool(_ clipboard: FakeClipboardText = FakeClipboardText(nil), _ system: CalculatorFormat.Separators = us) -> CalculatorTool {
    CalculatorTool(access: clipboard, system: system)
}

@MainActor private func rows(_ text: String, prefix: String? = nil, system: CalculatorFormat.Separators = us,
                  clipboard: FakeClipboardText = FakeClipboardText(nil)) async -> [ToolResult] {
    await tool(clipboard, system).results(for: ToolQuery(prefix: prefix, text: text)).rows
}

@MainActor
struct CalculatorToolTests {
    @Test func identity() {
        let t = tool()
        #expect(t.id == "calculator")
        #expect(t.prefixes.isEmpty && t.answersWithoutPrefix)
        #expect(t.symbol == "equal.square")
        #expect(t.name == "Calculator")
    }

    @Test func simpleExpressionGivesOneRow() async {
        let r = await rows("2+2")
        #expect(r.count == 1)
        #expect(r[0].id == "result")
        #expect(r[0].title == "2+2 = 4")
        #expect(r[0].symbol == "equal.square")
        #expect(r[0].returnTitle == "Copy")
        #expect(r[0].alternate?.title == "Copy with a dot")
        #expect(await tool().results(for: ToolQuery(prefix: nil, text: "2+2")).title == "Calculator")
    }

    @Test func returnCopiesInTheSystemFormatOptionReturnWithADot() async throws {
        let clipboard = FakeClipboardText(nil)
        let r = await rows("10/4", system: pl, clipboard: clipboard)
        #expect(r[0].title == "10/4 = 2,5")
        #expect(await r[0].perform?() == copied)
        #expect(clipboard.written == ["2,5"])
        #expect(await r[0].alternate?.perform() == copied)
        #expect(clipboard.written == ["2,5", "2.5"])
    }

    @Test func baseConversionCopiesDigitsOrWithPrefix() async {
        let clipboard = FakeClipboardText(nil)
        let r = await rows("35 dec in hex", clipboard: clipboard)
        #expect(r[0].title == "35 dec in hex = 23")
        #expect(r[0].alternate?.title == "Copy with prefix")
        _ = await r[0].perform?()
        _ = await r[0].alternate?.perform()
        #expect(clipboard.written == ["23", "0x23"])
    }

    @Test func binaryIsGroupedButCopiedPlain() async {
        let clipboard = FakeClipboardText(nil)
        let r = await rows("362 dec in bin", clipboard: clipboard)
        #expect(r[0].title == "362 dec in bin = 1 0110 1010")
        _ = await r[0].perform?()
        #expect(clipboard.written == ["101101010"])
    }

    @Test func decimalIntegerResultHasNoAlternate() async {
        let r = await rows("0xffff and 0xff00")
        #expect(r[0].title == "0xffff and 0xff00 = 65,280")
        #expect(r[0].alternate == nil)
    }

    @Test(arguments: ["safari", "1password", "e-mail", "rock and roll", "12 usd in pln", "2+", "1/0", "sqrt(-1)", "9^9999"])
    func nonExpressionsGiveNoRows(_ text: String) async {
        #expect(await rows(text).isEmpty)
    }

    @Test(arguments: ["e", "pi", "5"])
    func constantsAndNumbersGiveOneRow(_ text: String) async {
        #expect(await rows(text).count == 1)
    }

    @Test func prefixedQueryGivesNothing() async {
        #expect(await rows("2+2", prefix: "clip").isEmpty)
    }

    @Test func degreesByDefault() async {
        #expect(await rows("sin(90)").first?.title == "sin(90) = 1")
    }
}
