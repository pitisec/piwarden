import Foundation
import Synchronization
import Testing
@testable import PaletteTools

/// Stands in for the system pasteboard; every change of `text` bumps `changeCount`.
@MainActor
private final class FakeClipboardText: ClipboardTextAccess {
    var text: String? { didSet { count += 1 } }
    var isSensitive = false
    private var count = 0
    /// How many times `changeCount` was read: once per recognition the tool asks for.
    private(set) var changeCountReads = 0
    var changeCount: Int {
        changeCountReads += 1
        return count
    }
    private(set) var reads = 0
    private(set) var written: [String] = []

    init(_ text: String?, isSensitive: Bool = false) {
        self.text = text
        self.isSensitive = isSensitive
    }

    func currentText(maxBytes: Int) -> (text: String, isSensitive: Bool)? {
        reads += 1
        guard let text, text.utf8.count <= maxBytes else { return nil }
        return (text, isSensitive)
    }

    func write(_ text: String) {
        written.append(text)
        self.text = text
    }
}

private let compactSnake = #"{"user_name":"Ala","id":1}"#
private let prettyCamel = "{\n  \"userName\": \"Ala\",\n  \"id\": 1\n}"
private let replaced = ToolOutcome.dismiss(flash: "Replaced on the clipboard")
private let nothing = ToolOutcome.dismiss(flash: nil)

@MainActor
struct ConverterToolTests {
    private func query(_ raw: String) throws -> ToolQuery {
        guard case .prefixed(_, let query) = try #require(ToolRegistry([ConverterTool(access: FakeClipboardText(nil))]).route(raw)) else {
            throw CancellationError()
        }
        return query
    }

    private func section(_ clipboard: FakeClipboardText, _ raw: String) async throws -> ToolSection {
        await ConverterTool(access: clipboard).results(for: try query(raw))
    }

    /// The option titles (the info row left out).
    private func titles(_ clipboard: FakeClipboardText, _ raw: String) async throws -> [String] {
        try await section(clipboard, raw).rows.filter { $0.id != "info" }.map(\.title)
    }

    /// Runs a row's action (a row without one fails the test).
    private func run(_ perform: (@MainActor @Sendable () async -> ToolOutcome)?) async throws -> ToolOutcome {
        let perform = try #require(perform)
        return await perform()
    }

    private func isInfoOnly(_ section: ToolSection) -> Bool {
        section.rows.count == 1 && section.rows[0].id == "info" && section.rows[0].perform == nil
            && section.rows[0].title == "Nothing to convert on the clipboard"
    }

    @Test func identity() {
        let tool = ConverterTool(access: FakeClipboardText(nil))
        #expect(tool.id == "converter")
        #expect(tool.prefixes == ["clip"])
        #expect(!tool.answersWithoutPrefix)
        #expect(tool.symbol == "arrow.triangle.2.circlepath")
        #expect(tool.name == "Clipboard Converter")
        #expect(tool.summary == "JSON, letter case and Base64 of the text on the clipboard")
    }

    // MARK: - The info row

    @Test func sensitiveClipboardGivesOnlyTheInfoRow() async throws {
        let clipboard = FakeClipboardText(compactSnake, isSensitive: true)
        let result = try await section(clipboard, "clip ")
        #expect(isInfoOnly(result))
        #expect(result.title == "Clipboard")
        #expect(clipboard.written.isEmpty)
    }

    @Test func unknownWordGivesTheInfoRow() async throws {
        #expect(isInfoOnly(try await section(FakeClipboardText(compactSnake), "clip xyz")))
    }

    @Test func emptyClipboardGivesTheInfoRow() async throws {
        let result = try await section(FakeClipboardText(nil), "clip ")
        #expect(isInfoOnly(result))
        #expect(result.title == "Clipboard")
    }

    @Test(arguments: ["", "   "])
    func blankTextGivesTheInfoRow(text: String) async throws {
        #expect(isInfoOnly(try await section(FakeClipboardText(text), "clip ")))
    }

    @Test func textOverOneMegabyteGivesTheInfoRow() async throws {
        let big = "[" + String(repeating: "1,", count: 600_000) + "1]"
        #expect(isInfoOnly(try await section(FakeClipboardText(big), "clip ")))
    }

    // MARK: - Options

    @Test func bareClipListsDefaultsThenEncode() async throws {
        let result = try await section(FakeClipboardText(compactSnake), "clip ")
        #expect(result.title == "Clipboard · JSON · snake_case")
        #expect(result.rows.map(\.title) == ["Format JSON", "Keys to camelCase", "Encode to Base64"])
        #expect(result.rows.map(\.id) == ["pretty", "camelKeys", "base64Encode"])
        #expect(result.rows.allSatisfy { $0.symbol == "arrow.triangle.2.circlepath" && $0.perform != nil })
        #expect(result.rows[1].subtitle == #"{"userName":"Ala","id":1}"#)
    }

    @Test func prettyCamelOptions() async throws {
        let result = try await section(FakeClipboardText(prettyCamel), "clip ")
        #expect(result.title == "Clipboard · JSON · camelCase")
        #expect(result.rows.map(\.title) == ["Collapse JSON to One Line", "Keys to snake_case", "Encode to Base64"])
    }

    @Test func unknownStyleOptions() async throws {
        let clipboard = FakeClipboardText(#"{"user_name":1,"userId":2}"#)
        #expect(try await section(clipboard, "clip ").title == "Clipboard · JSON")
        #expect(try await titles(clipboard, "clip ") == ["Format JSON", "Keys to camelCase", "Keys to snake_case", "Encode to Base64"])
    }

    @Test(arguments: [
        ("clip format", "Format JSON"),
        ("clip sn", "Keys to snake_case"),
        ("clip zwi", "Collapse JSON to One Line"),
        ("clip CamelCase", "Keys to camelCase"),
    ])
    func wordSelectsOneOption(raw: String, expected: String) async throws {
        #expect(try await titles(FakeClipboardText(prettyCamel), raw) == [expected])
    }

    @Test func wordSelectsHiddenOptionOnCompact() async throws {
        #expect(try await titles(FakeClipboardText(compactSnake), "clip min") == ["Collapse JSON to One Line"])
        #expect(try await titles(FakeClipboardText(compactSnake), "clip snake") == ["Keys to snake_case"])
    }

    @Test(arguments: ["clip foo", "clip s", "clip ala"])
    func otherTextShowsTheInfoRow(raw: String) async throws {
        #expect(isInfoOnly(try await section(FakeClipboardText(compactSnake), raw)))
    }

    @Test func collisionNeverShowsThatKeyOption() async throws {
        let clipboard = FakeClipboardText(#"{"user_ID":1,"user_id":2}"#)
        #expect(try await titles(clipboard, "clip ") == ["Format JSON", "Encode to Base64"])
        #expect(try await titles(clipboard, "clip camel").isEmpty)
        #expect(try await titles(clipboard, "clip snake") == ["Keys to snake_case"])
    }

    @Test func noKeyOptionsWithoutMultiWordKeys() async throws {
        let clipboard = FakeClipboardText(#"{"id":1,"name":"Ala"}"#)
        #expect(try await titles(clipboard, "clip ") == ["Format JSON", "Encode to Base64"])
        #expect(try await titles(clipboard, "clip camel").isEmpty)
    }

    // MARK: - Text

    @Test func textShowsOnlyEncodingUnderTheBarePrefix() async throws {
        let result = try await section(FakeClipboardText("abc"), "clip ")
        #expect(result.title == "Clipboard · Text")
        #expect(result.rows.map(\.title) == ["Encode to Base64"])
    }

    @Test func performWritesAndFlashes() async throws {
        let clipboard = FakeClipboardText("hello world")
        let rows = try await section(clipboard, "clip upper").rows
        #expect(rows.map(\.title) == ["To UPPERCASE"])
        #expect(rows[0].subtitle == "HELLO WORLD")
        let outcome = try await run(rows[0].perform)
        #expect(outcome == replaced)
        #expect(clipboard.written == ["HELLO WORLD"])
    }

    @Test func caseShowsEveryTextOption() async throws {
        #expect(try await titles(FakeClipboardText("User name"), "clip CASE")
            == ["To UPPERCASE", "To lowercase", "To PascalCase", "To camelCase", "To snake_case", "To kebab-case"])
        #expect(try await titles(FakeClipboardText("User name"), "clip camel") == ["To camelCase"])
        #expect(try await titles(FakeClipboardText("abc"), "clip case") == ["To UPPERCASE", "To PascalCase"])
        #expect(try await titles(FakeClipboardText("abc"), "clip lower").isEmpty)
    }

    @Test(arguments: ["clip ca", "clip cam", "clip up", "clip lo", "clip pa", "clip ke"])
    func textPrefixesSelectNothing(raw: String) async throws {
        #expect(try await titles(FakeClipboardText("User name"), raw).isEmpty)
    }

    @Test func jsonGetsNoTextOptions() async throws {
        let clipboard = FakeClipboardText(#"{"a_b":1}"#)
        #expect(try await titles(clipboard, "clip upper").isEmpty)
        #expect(try await titles(clipboard, "clip snake") == ["Keys to snake_case"])
        #expect(try await titles(clipboard, "clip camel") == ["Keys to camelCase"])
    }

    // MARK: - Base64

    @Test func base64DecodeUnderTheBarePrefix() async throws {
        let clipboard = FakeClipboardText("aGVsbG8=")
        let result = try await section(clipboard, "clip ")
        #expect(result.title == "Clipboard · Base64")
        #expect(result.rows.map(\.title) == ["Decode from Base64"])
        #expect(result.rows[0].subtitle == "hello")
        #expect(try await run(result.rows[0].perform) == replaced)
        #expect(clipboard.written == ["hello"])
    }

    @Test(arguments: ["clip base64", "clip b64", "clip encode"])
    func wordSelectsEncoding(raw: String) async throws {
        let clipboard = FakeClipboardText("hello")
        let rows = try await section(clipboard, raw).rows
        #expect(rows.map(\.title) == ["Encode to Base64"])
        #expect(rows[0].subtitle == "aGVsbG8=")
        _ = try await run(rows[0].perform)
        #expect(clipboard.written == ["aGVsbG8="])
    }

    @Test(arguments: ["User", "file", "Window", "46aad14"])
    func wordThatDecodesStaysText(word: String) async throws {
        #expect(try await titles(FakeClipboardText(word), "clip upper") == ["To UPPERCASE"])
        #expect(try await titles(FakeClipboardText(word), "clip ") == ["Encode to Base64"])
    }

    @Test func decodeOnRequestForWhatOnlyDecodes() async throws {
        let clipboard = FakeClipboardText("Zm9v")
        #expect(try await titles(clipboard, "clip ") == ["Encode to Base64"])
        let rows = try await section(clipboard, "clip unbase64").rows
        #expect(rows.map(\.title) == ["Decode from Base64"])
        #expect(rows[0].subtitle == "foo")
        #expect(try await run(rows[0].perform) == replaced)
        #expect(clipboard.written == ["foo"])
    }

    @Test func base64ClipboardShowsOnlyDecodingUnderTheBarePrefix() async throws {
        #expect(try await titles(FakeClipboardText("aGVsbG8="), "clip ") == ["Decode from Base64"])
        #expect(try await titles(FakeClipboardText("aGVsbG8="), "clip base64") == ["Encode to Base64"])
    }

    @Test(arguments: ["clip ba", "clip de", "clip enc", "clip b6"])
    func base64PrefixesSelectNothing(raw: String) async throws {
        #expect(try await titles(FakeClipboardText("hello"), raw).isEmpty)
        #expect(try await titles(FakeClipboardText("aGVsbG8="), raw).isEmpty)
    }

    // MARK: - Actions

    @Test func returnWritesTheResult() async throws {
        let clipboard = FakeClipboardText(compactSnake)
        let rows = try await section(clipboard, "clip camel").rows
        #expect(try await run(rows.first?.perform) == replaced)
        #expect(clipboard.written == [#"{"userName":"Ala","id":1}"#])
    }

    /// The rows preview what was there when they were built: other content of the same format is not converted blind.
    @Test func returnWritesNothingWhenTheClipboardChangedToTheSameFormat() async throws {
        let clipboard = FakeClipboardText(compactSnake)
        let rows = try await section(clipboard, "clip format").rows
        clipboard.text = #"{"other_key":[]}"#
        #expect(try await run(rows.first?.perform) == nothing)
        #expect(clipboard.written.isEmpty)
    }

    /// A second Return (the palette still saying "Replaced") must not convert the result again.
    @Test func secondReturnDoesNotConvertTheResultAgain() async throws {
        let clipboard = FakeClipboardText("hello")
        let rows = try await section(clipboard, "clip base64").rows
        #expect(try await run(rows.first?.perform) == replaced)
        #expect(try await run(rows.first?.perform) == nothing)
        #expect(clipboard.written == ["aGVsbG8="])
    }

    @Test func changedClipboardIsNotOverwritten() async throws {
        let clipboard = FakeClipboardText(compactSnake)
        let rows = try await section(clipboard, "clip ").rows
        clipboard.text = "inne"
        #expect(try await run(rows.first?.perform) == nothing)
        #expect(clipboard.written.isEmpty)
    }

    @Test func textReturnWritesNothingWhenClipboardBecameJSON() async throws {
        let clipboard = FakeClipboardText("abc")
        let rows = try await section(clipboard, "clip upper").rows
        clipboard.text = #"{"a":1}"#
        #expect(try await run(rows.first?.perform) == nothing)
        #expect(clipboard.written.isEmpty)
    }

    @Test func returnWritesNothingWhenClipboardBecameSensitive() async throws {
        let clipboard = FakeClipboardText(compactSnake)
        let rows = try await section(clipboard, "clip ").rows
        clipboard.isSensitive = true
        #expect(try await run(rows.first?.perform) == nothing)
        #expect(clipboard.written.isEmpty)
    }

    @Test func returnWritesNothingWhenTheResultIsTheSameText() async throws {
        let clipboard = FakeClipboardText(prettyCamel)
        let rows = try await section(clipboard, "clip format").rows
        #expect(rows.first?.title == "Format JSON")
        #expect(try await run(rows.first?.perform) == nothing)
        #expect(clipboard.written.isEmpty)
    }

    @Test func returnWritesNothingOnNewCollision() async throws {
        let clipboard = FakeClipboardText(compactSnake)
        let rows = try await section(clipboard, "clip camel").rows
        clipboard.text = #"{"a_b":1,"aB":2}"#
        #expect(try await run(rows.first?.perform) == nothing)
        #expect(clipboard.written.isEmpty)
    }

    // MARK: - Cache

    @Test func recognitionIsCachedUntilTheClipboardChanges() async throws {
        let clipboard = FakeClipboardText(compactSnake)
        let tool = ConverterTool(access: clipboard)
        for raw in ["clip ", "clip f", "clip fo", "clip xyz"] { _ = await tool.results(for: try query(raw)) }
        #expect(clipboard.reads == 1)
        clipboard.text = prettyCamel
        #expect(await tool.results(for: try query("clip ")).rows.map(\.title)
            == ["Collapse JSON to One Line", "Keys to snake_case", "Encode to Base64"])
        #expect(clipboard.reads == 2)
    }

    @Test func concurrentMissesShareOneRecognition() async throws {
        let clipboard = FakeClipboardText(compactSnake)
        let format = CountingFormat()
        defer { format.open() }
        let tool = ConverterTool(access: clipboard, formats: [format])
        let q1 = try query("clip "), q2 = try query("clip fo"), q3 = try query("clip min")
        let first = Task { await tool.results(for: q1) }
        let second = Task { await tool.results(for: q2) }
        let third = Task { await tool.results(for: q3) }
        let deadline = ContinuousClock.now + .seconds(5)
        while clipboard.changeCountReads < 3 || format.recognitions < 1 {
            try #require(ContinuousClock.now < deadline, "the three queries never overlapped")
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(format.finished == 0)
        format.open()
        let counts = await [first.value.rows.count, second.value.rows.count, third.value.rows.count]
        #expect(counts == [3, 1, 1])
        #expect(clipboard.reads == 1)
        #expect(format.recognitions == 1)
        #expect(format.finished == 1)
    }
}

/// JSON behind a gate: a recognition starts at once but finishes only after `open()`, so a test
/// can hold it while other queries arrive.
private final class CountingFormat: ClipboardFormat {
    private struct State {
        var recognitions = 0
        var finished = 0
        var isOpen = false
    }

    private let json = JSONFormat()
    private let state = Mutex(State())
    private let gate = DispatchSemaphore(value: 0)
    var name: String { json.name }
    var recognitions: Int { state.withLock { $0.recognitions } }
    var finished: Int { state.withLock { $0.finished } }

    func open() {
        let first = state.withLock { state in
            defer { state.isOpen = true }
            return !state.isOpen
        }
        if first { gate.signal() }
    }

    func recognize(_ text: String) -> RecognizedContent? {
        let isOpen = state.withLock { state in
            state.recognitions += 1
            return state.isOpen
        }
        if !isOpen {
            gate.wait()
            gate.signal()
        }
        defer { state.withLock { $0.finished += 1 } }
        return json.recognize(text)
    }

    func apply(_ operation: ConverterOperation, to text: String) -> String? {
        json.apply(operation, to: text)
    }
}
