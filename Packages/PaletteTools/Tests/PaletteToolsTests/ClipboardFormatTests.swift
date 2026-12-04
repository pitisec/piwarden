import Foundation
import Testing
@testable import PaletteTools

@Suite struct ClipboardFormatTests {
    private let json = JSONFormat()

    private func recognized(_ text: String) throws -> RecognizedContent {
        try #require(json.recognize(text))
    }

    private func defaults(_ content: RecognizedContent) -> [ConverterOperation] {
        content.operations.filter(\.isShownByDefault).map(\.operation)
    }

    @Test func nameIsJSON() {
        #expect(json.name == "JSON")
    }

    @Test(arguments: ["", "hello", "42", #""text""#, "{a:1}", "[1,]"])
    func notJSONIsNotRecognized(text: String) {
        #expect(json.recognize(text) == nil)
    }

    @Test func compactSnake() throws {
        let content = try recognized(#"{"user_name":"Ala","id":1}"#)
        #expect(content.formatName == "JSON")
        #expect(content.style == "snake_case")
        #expect(content.summary == "JSON · snake_case")
        #expect(content.operations.map(\.operation) == [.pretty, .compact, .camelKeys, .snakeKeys, .base64Encode])
        #expect(defaults(content) == [.pretty, .camelKeys])
    }

    @Test func prettyCamel() throws {
        let content = try recognized("{\n  \"userName\": \"Ala\",\n  \"id\": 1\n}\n")
        #expect(content.style == "camelCase")
        #expect(content.summary == "JSON · camelCase")
        #expect(defaults(content) == [.compact, .snakeKeys])
    }

    @Test func unknownStyleShowsBothKeyOptions() throws {
        let content = try recognized(#"{"user_name":1,"userId":2}"#)
        #expect(content.style == nil)
        #expect(content.summary == "JSON")
        #expect(defaults(content) == [.pretty, .camelKeys, .snakeKeys])
    }

    /// Indented in another way than 2 spaces: both formatting and collapsing make sense.
    @Test func otherIndentationOffersFormatAndCollapse() throws {
        let content = try recognized("{\n    \"user_id\": 1\n}")
        #expect(defaults(content) == [.pretty, .compact, .camelKeys])
    }

    /// Renaming would change nothing: neither key option is offered, not even by its word.
    @Test(arguments: [#"{"id":1,"name":{"Title":"a_b"}}"#, "[1,2]", "{}", #"[{"ID":1,"__meta":2}]"#])
    func noMultiWordKeysOffersNoKeyOptions(text: String) throws {
        let content = try recognized(text)
        #expect(!content.operations.contains { $0.operation == .camelKeys || $0.operation == .snakeKeys })
    }

    @Test func oneMultiWordKeyAnywhereKeepsTheKeyOptions() throws {
        let content = try recognized(#"{"id":1,"list":[{"created_at":2}]}"#)
        #expect(content.operations.map(\.operation) == [.pretty, .compact, .camelKeys, .snakeKeys, .base64Encode])
    }

    @Test func collisionRemovesTheKeyOption() throws {
        // Only camelCase collides: both keys become "userId"; snake_case leaves them alone.
        let content = try recognized(#"{"user_ID":1,"user_id":2}"#)
        #expect(content.operations.map(\.operation) == [.pretty, .compact, .snakeKeys, .base64Encode])
        let other = try recognized(#"{"user_id":1,"userId":2}"#)
        #expect(other.operations.map(\.operation) == [.pretty, .compact, .base64Encode])
    }

    @Test func previewsAreOneLineResults() throws {
        let content = try recognized(#"{"user_name":"Ala","tags":["a"]}"#)
        let previews = Dictionary(uniqueKeysWithValues: content.operations.map { ($0.operation, $0.preview) })
        #expect(previews[.pretty] == #"{ "user_name": "Ala", "tags": [ "a" ] }"#)
        #expect(previews[.compact] == #"{"user_name":"Ala","tags":["a"]}"#)
        #expect(previews[.camelKeys] == #"{"userName":"Ala","tags":["a"]}"#)
        #expect(previews[.snakeKeys] == #"{"user_name":"Ala","tags":["a"]}"#)
    }

    @Test func previewIsCutAt80Characters() throws {
        let text = "[" + (0..<100).map(String.init).joined(separator: ",") + "]"
        let content = try recognized(text)
        for option in content.operations {
            #expect(option.preview.count == 80)
            #expect(option.preview.hasSuffix("…"))
            #expect(!option.preview.contains("\n"))
        }
    }

    @Test func previewHelper() {
        #expect(ConverterPreview.line("  a\n\t b  ") == "a b")
        #expect(ConverterPreview.line(String(repeating: "x", count: 80)) == String(repeating: "x", count: 80))
        #expect(ConverterPreview.line(String(repeating: "x", count: 81)) == String(repeating: "x", count: 79) + "…")
    }

    @Test func applyFormatsAndCollapses() {
        let text = #"{"a":[1,{"b":null}]}"#
        #expect(json.apply(.pretty, to: text) == "{\n  \"a\": [\n    1,\n    {\n      \"b\": null\n    }\n  ]\n}")
        #expect(json.apply(.compact, to: "{\n  \"a\" : [ 1 ]\n}\n") == #"{"a":[1]}"#)
    }

    @Test func applyKeysKeepsLayout() {
        #expect(json.apply(.camelKeys, to: #"{"user_name":1.0}"#) == #"{"userName":1.0}"#)
        #expect(json.apply(.snakeKeys, to: "{\n  \"userName\": 1.0\n}") == "{\n  \"user_name\": 1.0\n}")
    }

    @Test func applyFailsOnNonJSONOrCollision() {
        #expect(json.apply(.pretty, to: "hello") == nil)
        #expect(json.apply(.camelKeys, to: #"{"a_b":1,"aB":2}"#) == nil)
    }

    @Test func operationTitlesAndWords() {
        #expect(ConverterOperation.pretty.title(format: "JSON") == "Format JSON")
        #expect(ConverterOperation.compact.title(format: "JSON") == "Collapse JSON to One Line")
        #expect(ConverterOperation.camelKeys.title(format: "JSON") == "Keys to camelCase")
        #expect(ConverterOperation.snakeKeys.title(format: "JSON") == "Keys to snake_case")
        #expect(ConverterOperation.pretty.words == ["format", "beautify", "sformatuj", "ładnie"])
        #expect(ConverterOperation.compact.words == ["min", "minify", "unbeautify", "zwiń", "zwin"])
        #expect(ConverterOperation.camelKeys.words == ["camel", "camelcase"])
        #expect(ConverterOperation.snakeKeys.words == ["snake", "snake_case"])
    }

    @Test(arguments: [
        ("", nil as [ConverterOperation]?),
        ("format", [.pretty]), ("FORM", [.pretty]), ("beau", [.pretty]), ("ła", [.pretty]), ("sform", [.pretty]),
        ("mi", [.compact]), ("unb", [.compact]), ("zwi", [.compact]), ("zwiń", [.compact]),
        ("ca", [.camelKeys]), ("camelcase", [.camelKeys, .camel]), (" Camel ", [.camelKeys, .camel]),
        ("sn", [.snakeKeys]), ("snake_c", [.snakeKeys]), ("snake_case", [.snakeKeys, .snake]),
        ("s", []), ("f", []), ("foo", []), ("formatx", []), ("camel case", []),
    ])
    func wordSelection(text: String, expected: [ConverterOperation]?) {
        #expect(ConverterOperation.selected(by: text) == expected.map(Set.init))
    }
}
