import Foundation
import Testing
@testable import PaletteTools

@Suite struct TextFormatTests {
    private let text = TextFormat()

    @Test func nameIsTekst() {
        #expect(text.name == "Text")
        #expect(text.offersOpenRow == false)
        #expect(JSONFormat().offersOpenRow)
    }

    @Test func equalResultsAreNotOffered() throws {
        let content = try #require(text.recognize("abc"))
        #expect(content.formatName == "Text")
        #expect(content.style == nil)
        #expect(content.operations.map(\.operation) == [.upper, .pascal, .base64Encode])
        let upper = try #require(content.operations.first)
        #expect(upper.preview == "ABC")
    }

    @Test func allSixForMixedText() throws {
        let content = try #require(text.recognize("User name"))
        #expect(content.operations.map(\.operation) == [.upper, .lower, .pascal, .camel, .snake, .kebab, .base64Encode])
        #expect(content.operations.allSatisfy { !$0.isShownByDefault })
        #expect(content.operations.map(\.preview)
            == ["USER NAME", "user name", "UserName", "userName", "user_name", "user-name", "VXNlciBuYW1l"])
    }

    @Test func previewIsTheFirstLineOfTheResult() throws {
        let content = try #require(text.recognize("first line\nsecond"))
        let snake = try #require(content.operations.first { $0.operation == .snake })
        #expect(snake.preview == "first_line second")
    }

    @Test(arguments: [#"{"a_b":1}"#, "[1, 2]", "", "   ", "\n\t"])
    func notRecognized(input: String) {
        #expect(text.recognize(input) == nil)
    }

    @Test(arguments: [#""abc""#, "42", "---"])
    func scalarJSONAndSymbolsAreText(input: String) {
        #expect(text.recognize(input) != nil)
    }

    @Test func symbolsAndDigitsOfferOnlyEncoding() throws {
        #expect(try #require(text.recognize("---")).operations.map(\.operation) == [.base64Encode])
        #expect(try #require(text.recognize("42")).operations.map(\.operation) == [.base64Encode])
    }

    @Test func apply() {
        #expect(text.apply(.upper, to: "abc") == "ABC")
        #expect(text.apply(.kebab, to: "userName") == "user-name")
        #expect(text.apply(.pretty, to: "abc") == nil)
        #expect(text.apply(.camelKeys, to: "user_name") == nil)
        #expect(text.apply(.upper, to: #"{"a_b":1}"#) == nil)
        #expect(text.apply(.upper, to: "  ") == nil)
    }

    @Test func jsonFormatIgnoresTextOperations() throws {
        let json = JSONFormat()
        let content = try #require(json.recognize(#"{"a_b":1}"#))
        #expect(content.operations.allSatisfy { !ConverterOperation.textOperations.contains($0.operation) })
        for operation in ConverterOperation.textOperations {
            #expect(json.apply(operation, to: #"{"a_b":1}"#) == nil)
        }
    }

    @Test func titlesAndWords() {
        let titles = ConverterOperation.textOperations.map { $0.title(format: "JSON") }
        #expect(titles == ["To UPPERCASE", "To lowercase", "To PascalCase", "To camelCase", "To snake_case", "To kebab-case"])
        #expect(ConverterOperation.upper.words == ["upper", "wielkie"])
        #expect(ConverterOperation.lower.words == ["lower", "małe", "male"])
        #expect(ConverterOperation.pascal.words == ["pascal", "pascalcase"])
        #expect(ConverterOperation.camel.words == ["camel", "camelcase"])
        #expect(ConverterOperation.snake.words == ["snake", "snake_case"])
        #expect(ConverterOperation.kebab.words == ["kebab", "kebab-case"])
    }

    @Test func selectedByWords() {
        // Text operations need a whole word; JSON operations still match a prefix.
        #expect(ConverterOperation.selected(by: "CASE") == Set(ConverterOperation.textOperations))
        #expect(ConverterOperation.selected(by: " case ") == Set(ConverterOperation.textOperations))
        #expect(ConverterOperation.selected(by: "camel") == [.camel, .camelKeys])
        #expect(ConverterOperation.selected(by: "upper") == [.upper])
        #expect(ConverterOperation.selected(by: "WIELKIE") == [.upper])
        #expect(ConverterOperation.selected(by: "MAŁE") == [.lower])
        #expect(ConverterOperation.selected(by: "male") == [.lower])
        #expect(ConverterOperation.selected(by: "lower") == [.lower])
        #expect(ConverterOperation.selected(by: "pascalcase") == [.pascal])
        #expect(ConverterOperation.selected(by: "snake_case") == [.snake, .snakeKeys])
        #expect(ConverterOperation.selected(by: "kebab-case") == [.kebab])
        #expect(ConverterOperation.selected(by: "kebab") == [.kebab])
    }

    @Test(arguments: ["ca", "cas", "cam", "up", "upp", "lo", "ma", "mał", "pa", "pascal_", "ke", "kebab-", "sn", "snak", "wiel"])
    func prefixesSelectNoTextOperation(text: String) {
        let selected = ConverterOperation.selected(by: text) ?? []
        #expect(selected.isDisjoint(with: ConverterOperation.textOperations), "\(text)")
    }
}
