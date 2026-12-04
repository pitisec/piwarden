import Testing
@testable import PaletteTools

private struct StubTool: PaletteTool {
    let id = "stub"
    let prefix = "clip"
    let name = "Stub"
    let summary = "A stub"
    let symbol = "star"
    func results(for query: ToolQuery) async -> ToolSection { ToolSection(title: "Stub", rows: []) }
}

struct ToolRegistryTests {
    private let registry = ToolRegistry([StubTool()])

    @Test func prefixNeedsWhitespace() {
        #expect(registry.match("clip", hasScopes: false) == nil)
        #expect(registry.match("clip ", hasScopes: false)?.query.text == "")
    }

    @Test func prefixIgnoresCase() {
        #expect(registry.match("CLIP snake", hasScopes: false)?.query == ToolQuery(prefix: "clip", text: "snake"))
    }

    @Test func textIsTrimmed() {
        #expect(registry.match("  clip   upper  ", hasScopes: false)?.query.text == "upper")
    }

    @Test func noToolWithScopes() {
        #expect(registry.match("clip x", hasScopes: true) == nil)
    }

    @Test func otherWordIsNoTool() {
        #expect(registry.match("clipboard x", hasScopes: false) == nil)
        #expect(registry.match("x clip y", hasScopes: false) == nil)
    }

    @Test func emptyRegistryMatchesNothing() {
        #expect(ToolRegistry([]).match("clip x", hasScopes: false) == nil)
    }
}
