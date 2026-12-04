import Foundation
import Synchronization
import Testing
@testable import PaletteTools

private let home = "/Users/test"

/// A search double: records every call and answers with the scripted hits, cut to the limit.
private final class FakeSearch: FileSearching {
    struct Call: Equatable {
        let pattern: NamePattern
        let folders: [String]
        let limit: Int
        var kind = FileKind.any
    }

    private let state: Mutex<(hits: [FileHit], calls: [Call])>

    init(_ hits: [FileHit] = []) { state = Mutex((hits, [])) }

    var calls: [Call] { state.withLock { $0.calls } }

    func files(matching pattern: NamePattern, in folders: [String], limit: Int, kind: FileKind) async -> [FileHit] {
        state.withLock { state in
            state.calls.append(Call(pattern: pattern, folders: folders, limit: limit, kind: kind))
            return Array(state.hits.prefix(limit))
        }
    }
}

/// Opener that records its calls and answers `open` with a fixed result.
private final class FakeOpener: FileOpening {
    private let succeeds: Bool
    private let calls = Mutex<(opened: [String], revealed: [String])>(([], []))

    init(succeeds: Bool = true) { self.succeeds = succeeds }

    var opened: [String] { calls.withLock { $0.opened } }
    var revealed: [String] { calls.withLock { $0.revealed } }

    @MainActor func open(fileAt path: String) async -> Bool {
        calls.withLock { $0.opened.append(path) }
        return succeeds
    }

    @MainActor func revealInFinder(path: String) {
        calls.withLock { $0.revealed.append(path) }
    }
}

/// A value that a test can change between queries.
private final class Box<Value: Sendable>: Sendable {
    private let value: Mutex<Value>
    init(_ value: Value) { self.value = Mutex(value) }
    func get() -> Value { value.withLock { $0 } }
    func set(_ newValue: Value) { value.withLock { $0 = newValue } }
}

private func file(_ path: String) -> FileHit { FileHit(path: path, isDirectory: false) }
private func folder(_ path: String) -> FileHit { FileHit(path: path, isDirectory: true) }

private func tool(
    _ search: FakeSearch, opener: FakeOpener = FakeOpener(),
    settings: FileSearchSettings = FileSearchSettings(), allowed: [String] = ["/"], debounce: Duration = .zero,
    askAccess: (@MainActor @Sendable () -> Void)? = nil
) -> FilesTool {
    FilesTool(
        search: search, opener: opener, settings: { settings }, allowedFolders: { allowed }, homeDirectory: home,
        debounce: debounce, askAccess: askAccess)
}

private func unprefixed(_ text: String) -> ToolQuery { ToolQuery(prefix: nil, text: text) }
private func prefixed(_ text: String, prefix: String = "f") -> ToolQuery { ToolQuery(prefix: prefix, text: text) }

/// `count` distinct files whose names contain "rap", all inside the home directory.
private func rapHits(_ count: Int) -> [FileHit] {
    (0..<count).map { file("\(home)/Dev/rap\($0).txt") }
}

@Suite struct FilesToolTests {
    @Test func identity() {
        let files = tool(FakeSearch())
        #expect(files.id == "files")
        #expect(files.prefixes == ["f", "d"])
        #expect(files.answersWithoutPrefix)
        #expect(files.symbol == "doc.text.magnifyingglass")
        #expect(files.name == "Files and Folders")
        #expect(files.summary == "Find files with f and a space, folders with d")
    }

    @Test func unprefixedQueryNeedsThreeCharacters() async {
        let search = FakeSearch(rapHits(30))
        let files = tool(search)

        #expect(await files.results(for: unprefixed("ra")).rows.isEmpty)
        #expect(search.calls.isEmpty)

        let section = await files.results(for: unprefixed("rap"))
        #expect(search.calls.map(\.limit) == [20])
        #expect(search.calls.map(\.pattern) == [NamePattern.contains("rap")])
        #expect(section.rows.count == 5)
        #expect(section.title == "Files")
    }

    @Test func prefixedQueryFromOneCharacter() async {
        let search = FakeSearch(rapHits(300))
        let files = tool(search)

        let section = await files.results(for: prefixed("r"))
        #expect(search.calls.map(\.limit) == [200])
        #expect(section.rows.count == 50)
        #expect(section.title == "Files")

        #expect(await files.results(for: prefixed("")).rows.isEmpty)
        #expect(await files.results(for: prefixed("rap", prefix: "clip")).rows.isEmpty)
        #expect(search.calls.count == 1)
    }

    @Test func searchesOnlyTheFilterFolders() async {
        let first = FileSearchSettings(includeFolders: ["~", "~/Dev", "/Volumes/Dane"])
        let second = FileSearchSettings(includeFolders: ["~/Documents"])
        let settings = Box(first)
        let search = FakeSearch()
        let files = FilesTool(
            search: search, opener: FakeOpener(), settings: { settings.get() }, allowedFolders: { ["/"] },
            homeDirectory: home, debounce: .zero)

        _ = await files.results(for: prefixed("rap"))
        settings.set(second)
        _ = await files.results(for: prefixed("rap"))

        #expect(search.calls.map(\.folders) == [["/Users/test", "/Volumes/Dane"], ["/Users/test/Documents"]])
    }

    @Test func searchesOnlyAllowedFolders() async {
        let settings = FileSearchSettings(includeFolders: ["~/Dev", "~/Documents", "/Volumes/Dane"])
        let allowed = Box(["/Users/test/Dev", "/Volumes/Dane/"])
        let search = FakeSearch([file("\(home)/Dev/rap.txt")])
        let files = FilesTool(
            search: search, opener: FakeOpener(), settings: { settings }, allowedFolders: { allowed.get() },
            homeDirectory: home, debounce: .zero)

        #expect(await files.results(for: prefixed("rap")).rows.map(\.id) == ["\(home)/Dev/rap.txt"])
        allowed.set(["~"])
        _ = await files.results(for: prefixed("rap"))
        allowed.set(["/Users/test/Dev/app"])
        let section = await files.results(for: prefixed("rap"))

        #expect(search.calls.map(\.folders) == [
            ["/Users/test/Dev", "/Volumes/Dane"], ["/Users/test/Dev", "/Users/test/Documents"],
        ])
        #expect(section.rows.map(\.id) == ["access"])
    }

    @MainActor @Test func noAllowedFolderGivesAccessRowForPrefix() async {
        let search = FakeSearch(rapHits(3))
        let asked = Box(0)
        let files = tool(search, allowed: [], askAccess: { asked.set(asked.get() + 1) })

        for query in [prefixed("rap"), prefixed("", prefix: "d")] {
            let rows = await files.results(for: query).rows
            #expect(rows.map(\.id) == ["access"])
            #expect(rows.first?.title == "Allow searching files in Settings › Tools")
            #expect(rows.first?.symbol == "lock")
        }
        #expect(search.calls.isEmpty)

        let row = await files.results(for: prefixed("rap")).rows.first
        let perform = try! #require(row?.perform)
        #expect(await perform() == .dismiss(flash: nil))
        #expect(asked.get() == 1)

        let informOnly = await tool(search, allowed: []).results(for: prefixed("rap")).rows
        #expect(informOnly.map(\.id) == ["access"])
        #expect(informOnly.first?.perform == nil)
    }

    @Test func noAllowedFolderGivesNothingWithoutPrefix() async {
        let search = FakeSearch(rapHits(3))
        #expect(await tool(search, allowed: []).results(for: unprefixed("rap")).rows.isEmpty)
        #expect(await tool(search, allowed: ["/Volumes"]).results(for: unprefixed("rap")).rows.isEmpty)
        #expect(search.calls.isEmpty)
    }

    @Test func noSearchFoldersMeansNoSearch() async {
        let search = FakeSearch(rapHits(3))
        let files = tool(search, settings: FileSearchSettings(includeFolders: ["Dev"]))

        #expect(await files.results(for: prefixed("rap")).rows.isEmpty)
        #expect(await files.results(for: unprefixed("rap")).rows.isEmpty)
        #expect(search.calls.isEmpty)
    }

    @Test func filtersHitsAfterSearching() async {
        let search = FakeSearch([
            file("\(home)/Library/Caches/rap.txt"),
            file("\(home)/Dev/app/node_modules/rap.js"),
            file("\(home)/Dev/rap.md"),
        ])
        let rows = await tool(search).results(for: prefixed("rap")).rows

        #expect(rows.map(\.id) == ["\(home)/Dev/rap.md"])
    }

    @Test func rowsForFilesAndFolders() async throws {
        let path = "\(home)/Dev/raport.pdf"
        let search = FakeSearch([
            file(path),
            folder("\(home)/Dev/raporty"),
            file("/Volumes/Dane/raport.pdf"),
            file("\(home)/raport.txt"),
        ])
        let settings = FileSearchSettings(includeFolders: ["~", "/Volumes/Dane"])
        let rows = await tool(search, settings: settings).results(for: unprefixed("raport")).rows
        let byPath = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })

        let row = try #require(byPath[path])
        #expect(row.title == "raport.pdf")
        #expect(row.subtitle == "~/Dev")
        #expect(row.symbol == "doc")
        #expect(row.filePath == path)
        #expect(row.returnTitle == "Open")
        #expect(row.alternate?.title == "Show in Finder")

        let directory = try #require(byPath["\(home)/Dev/raporty"])
        #expect(directory.symbol == "folder")
        #expect(directory.title == "raporty")
        #expect(directory.filePath == "\(home)/Dev/raporty")

        #expect(byPath["/Volumes/Dane/raport.pdf"]?.subtitle == "/Volumes/Dane")
        #expect(byPath["\(home)/raport.txt"]?.subtitle == "~")
    }

    @Test func ranksByMatchThenShorterPath() async {
        let search = FakeSearch([
            file("\(home)/Dev/deep/rap.txt"),
            file("\(home)/other.txt"),
            file("\(home)/Dev/my rap notes.txt"),
            file("\(home)/rap.txt"),
            file("\(home)/Dev/rap.txt"),
        ])
        let rows = await tool(search).results(for: prefixed("rap")).rows

        // "other.txt" does not match the text: Spotlight found it some other way.
        #expect(rows.map(\.id) == [
            "\(home)/rap.txt",
            "\(home)/Dev/rap.txt",
            "\(home)/Dev/deep/rap.txt",
            "\(home)/Dev/my rap notes.txt",
        ])
    }

    @Test func repeatedHitIsShownOnce() async {
        let search = FakeSearch([file("\(home)/rap.txt"), file("\(home)/rap.txt")])
        let rows = await tool(search).results(for: prefixed("rap")).rows

        #expect(rows.map(\.id) == ["\(home)/rap.txt"])
    }

    @Test func diacriticsInsensitive() async {
        let decomposed = "\(home)/Żółw.txt".decomposedStringWithCanonicalMapping
        let rows = await tool(FakeSearch([file(decomposed)])).results(for: prefixed("zolw")).rows

        #expect(rows.count == 1)
    }

    @MainActor @Test func openAndReveal() async throws {
        let path = "\(home)/Dev/raport.pdf"
        let opener = FakeOpener()
        let row = try #require(await tool(FakeSearch([file(path)]), opener: opener)
            .results(for: prefixed("raport")).rows.first)
        let open = try #require(row.perform)
        let reveal = try #require(row.alternate)

        #expect(await open() == .dismiss(flash: nil))
        #expect(opener.opened == [path])
        #expect(await reveal.perform() == .dismiss(flash: nil))
        #expect(opener.revealed == [path])

        let failing = FakeOpener(succeeds: false)
        let other = try #require(await tool(FakeSearch([file(path)]), opener: failing)
            .results(for: prefixed("raport")).rows.first)
        let openFailing = try #require(other.perform)
        #expect(await openFailing() == .keepOpen)
        #expect(failing.opened == [path])
    }

    @Test func cancelledWhileWaitingDoesNotSearch() async throws {
        let search = FakeSearch(rapHits(3))
        let files = tool(search, debounce: .milliseconds(200))

        let task = Task { await files.results(for: prefixed("rap")) }
        try await Task.sleep(for: .milliseconds(20))
        task.cancel()

        #expect(await task.value.rows.isEmpty)
        #expect(search.calls.isEmpty)
    }

    // MARK: - Folders

    @Test func dPrefixGivesFolders() async {
        let search = FakeSearch([file("\(home)/Dev/raport.pdf"), folder("\(home)/Dev/raporty")])
        let section = await tool(search).results(for: prefixed("raport", prefix: "d"))
        #expect(section.title == "Folders")
        #expect(section.rows.map(\.id) == ["\(home)/Dev/raporty"])
        #expect(section.rows.first?.symbol == "folder")
        #expect(section.rows.first?.subtitle == "~/Dev")
        #expect(search.calls.map(\.kind) == [.folders])
        #expect(search.calls.map(\.limit) == [200])
    }

    @Test func filesPrefixAsksForFilesOnlyAndUnprefixedForBoth() async {
        let search = FakeSearch()
        _ = await tool(search).results(for: prefixed("rap"))
        _ = await tool(search).results(for: unprefixed("rap"))
        #expect(search.calls.map(\.kind) == [.files, .any])
    }

    @Test func filesPrefixDropsFolderHits() async {
        let search = FakeSearch([file("\(home)/Dev/raport.pdf"), folder("\(home)/Dev/raporty")])
        let rows = await tool(search).results(for: prefixed("raport")).rows
        #expect(rows.map(\.id) == ["\(home)/Dev/raport.pdf"])
    }

    @Test func foldersKeepExclusions() async {
        let search = FakeSearch([
            folder("\(home)/Library/Caches/rap"),
            folder("\(home)/Dev/app/node_modules/rap"),
            folder("\(home)/Dev/rap"),
        ])
        let rows = await tool(search).results(for: prefixed("rap", prefix: "d")).rows
        #expect(rows.map(\.id) == ["\(home)/Dev/rap"])
    }

    // MARK: - Name fragments

    @Test func prefixedTextBecomesFragments() async {
        let search = FakeSearch()
        _ = await tool(search).results(for: prefixed("rap mies"))
        #expect(search.calls.map(\.pattern) == [NamePattern(fragments: ["rap", "mies"], anywhere: false)])
    }

    @Test func leadingStarMeansAnywhere() async {
        let search = FakeSearch()
        _ = await tool(search).results(for: prefixed("*ortmies", prefix: "d"))
        _ = await tool(search).results(for: prefixed("*ortmies"))
        #expect(search.calls.map(\.pattern) == [
            NamePattern(fragments: ["ortmies"], anywhere: true), NamePattern(fragments: ["ortmies"], anywhere: true),
        ])
    }

    @Test func unprefixedTextStaysWhole() async {
        let search = FakeSearch()
        _ = await tool(search).results(for: unprefixed("rap mies"))
        #expect(search.calls.map(\.pattern) == [NamePattern.contains("rap mies")])
    }

    @Test func onlyStarsSearchNothing() async {
        let search = FakeSearch(rapHits(3))
        #expect(await tool(search).results(for: prefixed("* *")).rows.isEmpty)
        #expect(await tool(search).results(for: prefixed("*")).rows.isEmpty)
        #expect(search.calls.isEmpty)
    }

    @Test func fragmentsMatchByJoinedText() async {
        let path = "\(home)/Dokumenty/RaportMiesieczny.txt"
        let rows = await tool(FakeSearch([file(path)])).results(for: prefixed("rap mies")).rows
        #expect(rows.map(\.id) == [path])
    }
}
