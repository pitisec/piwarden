import Foundation
import Testing
@testable import PaletteTools

@Suite struct TextCaseTests {
    private static let styles: [ConverterOperation] = [.upper, .lower, .pascal, .camel, .snake, .kebab]

    private func all(_ text: String) -> [String] {
        Self.styles.map { TextCase.apply($0, to: text) }
    }

    @Test(arguments: [
        ("user name", ["USER NAME", "user name", "UserName", "userName", "user_name", "user-name"]),
        ("userName", ["USERNAME", "username", "UserName", "userName", "user_name", "user-name"]),
        ("HTMLParser", ["HTMLPARSER", "htmlparser", "HtmlParser", "htmlParser", "html_parser", "html-parser"]),
        ("item2Count", ["ITEM2COUNT", "item2count", "Item2Count", "item2Count", "item2_count", "item2-count"]),
        ("user-name.v2/x", ["USER-NAME.V2/X", "user-name.v2/x", "UserNameV2X", "userNameV2X", "user_name_v2_x", "user-name-v2-x"]),
    ])
    func table(input: String, expected: [String]) {
        #expect(all(input) == expected)
    }

    @Test func polish() {
        #expect(TextCase.apply(.upper, to: "zażółć gęślą") == "ZAŻÓŁĆ GĘŚLĄ")
        #expect(TextCase.apply(.snake, to: "zażółć gęślą") == "zażółć_gęślą")
        #expect(TextCase.apply(.pascal, to: "zażółć gęślą") == "ZażółćGęślą")
        #expect(TextCase.apply(.lower, to: "ZAŻÓŁĆ") == "zażółć")
    }

    @Test func linesKeepTheirEndings() {
        #expect(TextCase.apply(.snake, to: "a b\r\n\r\nc d") == "a_b\r\n\r\nc_d")
        #expect(TextCase.apply(.kebab, to: "a b\n\nc d\n") == "a-b\n\nc-d\n")
        #expect(TextCase.apply(.camel, to: "first line\rsecond line") == "firstLine\rsecondLine")
        #expect(TextCase.apply(.upper, to: "a b\r\nc") == "A B\r\nC")
    }

    @Test(arguments: ["---", "   ", "123", "- . /", "!!", "-- !! --", ""])
    func textWithoutWordsIsUnchangedByStyles(text: String) {
        for operation: ConverterOperation in [.pascal, .camel, .snake, .kebab] {
            #expect(TextCase.apply(operation, to: text) == text, "\(operation)")
        }
    }

    @Test func otherCharactersBelongToTheWord() {
        #expect(TextCase.apply(.snake, to: "a,b c") == "a,b_c")
        #expect(TextCase.apply(.snake, to: "\tuser  name_") == "user_name")
    }

    @Test func separatorsAtTheEndsAreDroppedAndRunsCountAsOne() {
        #expect(TextCase.apply(.snake, to: "__init__") == "init")
        #expect(TextCase.apply(.snake, to: "/usr/local/bin") == "usr_local_bin")
        #expect(TextCase.apply(.pascal, to: "v1.2.3") == "V123")
        #expect(TextCase.apply(.kebab, to: "--a__b..c//") == "a-b-c")
    }

    @Test func otherWhitespaceSeparatesWords() {
        #expect(TextCase.apply(.snake, to: "user\u{00A0}name") == "user_name")
        #expect(TextCase.apply(.camel, to: "user\u{2003}full\u{3000}name") == "userFullName")
        #expect(TextCase.words(in: "a\u{00A0}b") == ["a", "b"])
    }

    @Test func firstLetterIsTitleCased() {
        #expect(TextCase.apply(.pascal, to: "ßtraße") == "Sstraße")
        #expect(TextCase.apply(.pascal, to: "ǆungla") == "ǅungla")
        #expect(TextCase.apply(.camel, to: "die ßtraße") == "dieSstraße")
        #expect(TextCase.apply(.camel, to: "na ǆungla") == "naǅungla")
        #expect(TextCase.apply(.upper, to: "straße") == "STRASSE")
    }

    @Test func words() {
        #expect(TextCase.words(in: "HTMLParser item2Count") == ["HTML", "Parser", "item2", "Count"])
        #expect(TextCase.words(in: "__a--b..c//d\t\te") == ["a", "b", "c", "d", "e"])
        #expect(TextCase.words(in: "userID") == ["user", "ID"])
        #expect(TextCase.words(in: "---").isEmpty)
    }

    @Test func nonTextOperationsLeaveTheTextAlone() {
        #expect(TextCase.apply(.pretty, to: "user name") == "user name")
        #expect(TextCase.apply(.snakeKeys, to: "userName") == "userName")
    }

    @Test func largeTextIsConvertedInLinearTime() {
        let text = String(repeating: "someWord another-word\n", count: 40_000)
        let start = ContinuousClock.now
        let snake = TextCase.apply(.snake, to: text)
        #expect(snake.hasPrefix("some_word_another_word\nsome_word"))
        #expect(ContinuousClock.now - start < .seconds(10))
    }
}
