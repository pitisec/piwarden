import Testing
@testable import PaletteTools

private struct StubTool: PaletteTool {
    var id = "stub"
    var prefixes = ["clip"]
    var answersWithoutPrefix = false
    let name = "Stub"
    let summary = "A stub"
    let symbol = "star"
    func results(for query: ToolQuery) async -> ToolSection { ToolSection(title: "Stub", rows: []) }
}

private func prefixed(_ route: ToolRoute?) -> (id: String, query: ToolQuery)? {
    if case .prefixed(let tool, let query) = route { return (tool.id, query) }
    return nil
}

private func unprefixed(_ route: ToolRoute?) -> (ids: [String], query: ToolQuery)? {
    if case .unprefixed(let tools, let query) = route { return (tools.map(\.id), query) }
    return nil
}

struct ToolRegistryTests {
    private let registry = ToolRegistry([StubTool()])

    @Test func prefixNeedsWhitespace() {
        #expect(prefixed(registry.route("clip")) == nil)
        #expect(prefixed(registry.route("clip "))?.query.text == "")
    }

    @Test func prefixIgnoresCase() {
        #expect(prefixed(registry.route("CLIP snake"))?.query == ToolQuery(prefix: "clip", text: "snake"))
    }

    @Test func textIsTrimmed() {
        #expect(prefixed(registry.route("  clip   upper  "))?.query.text == "upper")
    }

    @Test func otherWordIsNoTool() {
        #expect(registry.route("clipboard x") == nil)
        #expect(registry.route("x clip y") == nil)
    }

    @Test func emptyRegistryRoutesNowhere() {
        #expect(ToolRegistry([]).route("clip x") == nil)
    }

    @Test func routesUnprefixedTextToToolsWithoutPrefixInOrder() {
        let r = ToolRegistry([StubTool(id: "calc", prefixes: [], answersWithoutPrefix: true), StubTool(),
                              StubTool(id: "apps", prefixes: [], answersWithoutPrefix: true)])
        let route = unprefixed(r.route("  2+2 "))
        #expect(route?.ids == ["calc", "apps"])
        #expect(route?.query == ToolQuery(prefix: nil, text: "2+2"))
    }

    @Test func emptyTextRoutesNowhere() {
        let r = ToolRegistry([StubTool(id: "calc", prefixes: [], answersWithoutPrefix: true)])
        #expect(r.route("") == nil)
        #expect(r.route("   ") == nil)
    }

    @Test func prefixWinsOverUnprefixed() {
        let r = ToolRegistry([StubTool(id: "calc", prefixes: [], answersWithoutPrefix: true), StubTool()])
        #expect(prefixed(r.route("clip 2+2"))?.id == "stub")
    }

    @Test func toolWithTwoPrefixes() {
        let r = ToolRegistry([StubTool(id: "files", prefixes: ["f", "d"])])
        #expect(prefixed(r.route("f notes"))?.query == ToolQuery(prefix: "f", text: "notes"))
        #expect(prefixed(r.route("D notes"))?.query == ToolQuery(prefix: "d", text: "notes"))
        #expect(prefixed(r.route("f notes"))?.id == "files")
    }

    @Test func noUnprefixedToolsGivesNil() {
        #expect(registry.route("2+2") == nil)
    }
}
