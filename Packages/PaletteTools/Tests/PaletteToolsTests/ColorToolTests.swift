import Foundation
import Testing
@testable import PaletteTools

@MainActor private final class FakePanel: ColorPanelOpening {
    private(set) var colors: [ColorValue] = []
    func open(_ color: ColorValue) { colors.append(color) }
}

private func c(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) -> ColorValue {
    ColorValue(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, alpha: a)
}

@MainActor private func rows(_ text: String, prefix: String? = nil, panel: FakePanel = FakePanel(),
                             clipboard: FakeClipboardText = FakeClipboardText(nil)) async -> [ToolResult] {
    await ColorTool(panel: panel, access: clipboard).results(for: ToolQuery(prefix: prefix, text: text)).rows
}

@MainActor
struct ColorToolTests {
    @Test func identity() async {
        let t = ColorTool(panel: FakePanel(), access: FakeClipboardText(nil))
        #expect(t.id == "colors")
        #expect(t.prefixes.isEmpty && t.answersWithoutPrefix)
        #expect(t.name == "Colors")
        #expect(await t.results(for: ToolQuery(prefix: nil, text: "#343434")).title == "Color")
    }

    @Test func rowOpensThePanelOrCopiesHex() async {
        let panel = FakePanel()
        let clipboard = FakeClipboardText(nil)
        let r = await rows("rgb 34 54 120", panel: panel, clipboard: clipboard)
        #expect(r.count == 1)
        let row = r[0]
        #expect(row.id == "color")
        #expect(row.title == "#223678")
        #expect(row.subtitle == "rgb(34, 54, 120) · hsl(226, 56%, 30%)")
        #expect(row.color == ToolColor(red: 34.0 / 255, green: 54.0 / 255, blue: 120.0 / 255))
        #expect(row.returnTitle == "Adjust in the Color Panel")
        #expect(row.alternate?.title == "Copy hex")
        #expect(await row.perform?() == .dismiss(flash: nil))
        #expect(panel.colors == [c(34, 54, 120)])
        #expect(clipboard.written.isEmpty)
        #expect(await row.alternate?.perform() == .dismiss(flash: "Copied"))
        #expect(clipboard.written == ["#223678"])
    }

    @Test func swatchKeepsTheAlpha() async {
        #expect(await rows("#34343480").first?.color?.alpha == 128.0 / 255)
    }

    @Test func nothingUnderAPrefixOrForOtherText() async {
        #expect(await rows("#343434", prefix: "f").isEmpty)
        #expect(await rows("safari").isEmpty)
        #expect(await rows("2+2").isEmpty)
    }
}
