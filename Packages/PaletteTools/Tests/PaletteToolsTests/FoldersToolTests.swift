import Foundation
import Synchronization
import Testing
@testable import PaletteTools

/// Records the folders opened and shown in Finder.
private final class FakeFolderOpener: FileOpening {
    private let calls = Mutex<(opened: [String], revealed: [String])>(([], []))
    var opened: [String] { calls.withLock { $0.opened } }
    var revealed: [String] { calls.withLock { $0.revealed } }
    @MainActor func open(fileAt path: String) async -> Bool { calls.withLock { $0.opened.append(path) }; return true }
    @MainActor func revealInFinder(path: String) { calls.withLock { $0.revealed.append(path) } }
}

private func ids(_ tool: FoldersTool, _ text: String, prefix: String? = nil) async -> [String] {
    await tool.results(for: ToolQuery(prefix: prefix, text: text)).rows.map(\.id)
}

@Suite struct FoldersToolTests {
    let tool = FoldersTool(opener: FakeFolderOpener(), homeDirectory: "/Users/alex/")

    @Test func downloadsFromFourLetters() async {
        #expect(await ids(tool, "dow").isEmpty)
        #expect(await ids(tool, "down") == ["/Users/alex/Downloads"])
        #expect(await ids(tool, "download") == ["/Users/alex/Downloads"])
        #expect(await ids(tool, "Downloads") == ["/Users/alex/Downloads"])
        #expect(await ids(tool, "downloadsx").isEmpty)
    }

    @Test func desktopFromFourLetters() async {
        #expect(await ids(tool, "des").isEmpty)
        #expect(await ids(tool, "desk") == ["/Users/alex/Desktop"])
        #expect(await ids(tool, " DESKTOP ") == ["/Users/alex/Desktop"])
        #expect(await ids(tool, "desktops").isEmpty)
    }

    @Test func onlyWithoutPrefix() async {
        #expect(await ids(tool, "down", prefix: "d").isEmpty)
        #expect(await ids(tool, "").isEmpty)
        #expect(await ids(tool, "anything").isEmpty)
    }

    @Test func returnOpensOptionReturnReveals() async throws {
        let opener = FakeFolderOpener()
        let tool = FoldersTool(opener: opener, homeDirectory: "/Users/alex")
        let row = try #require(await tool.results(for: ToolQuery(prefix: nil, text: "desk")).rows.first)
        #expect(row.subtitle == "~/Desktop")
        #expect(row.filePath == "/Users/alex/Desktop")
        _ = await row.perform?()
        _ = await row.alternate?.perform()
        #expect(opener.opened == ["/Users/alex/Desktop"])
        #expect(opener.revealed == ["/Users/alex/Desktop"])
    }
}
