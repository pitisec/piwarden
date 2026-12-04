import Foundation
import Testing
@testable import PaletteTools

@Suite struct Base64FormatTests {
    private let base64 = Base64Format()

    @Test func recognizesBase64() throws {
        #expect(base64.name == "Base64")
        let content = try #require(base64.recognize("aGVsbG8="))
        #expect(content.formatName == "Base64")
        #expect(content.style == nil)
        #expect(content.summary == "Base64")
        #expect(content.operations.map(\.operation) == [.base64Decode, .base64Encode])
        #expect(content.operations.map(\.isShownByDefault) == [true, false])
        #expect(content.operations.map(\.preview) == ["hello", "YUdWc2JHOD0="])
    }

    @Test func plainWordIsNotBase64() {
        #expect(base64.recognize("hello") == nil)
        #expect(base64.recognize("test") == nil)
    }

    @Test(arguments: Base64TextTests.plainWordsThatDecode + ["Zm9v", "74ebe0f", "35522ae", "aGVsbG8"])
    func wordThatOnlyDecodesIsNotRecognized(text: String) {
        #expect(base64.recognize(text) == nil, "\(text)")
    }

    @Test(arguments: ["aGVsbG8=", "aGVsbG8gd29ybGQ=", "aGk=", "5pel5pys6Kqe"])
    func realBase64IsRecognized(text: String) {
        #expect(base64.recognize(text)?.formatName == "Base64", "\(text)")
    }

    @Test func encodedJSONIsBase64() throws {
        let content = try #require(base64.recognize("eyJhIjoxfQ=="))
        #expect(content.formatName == "Base64")
        #expect(content.operations.first?.preview == #"{"a":1}"#)
    }

    @Test func apply() {
        #expect(base64.apply(.base64Decode, to: "aGVsbG8=") == "hello")
        #expect(base64.apply(.base64Encode, to: "aGVsbG8=") == "YUdWc2JHOD0=")
        #expect(base64.apply(.base64Decode, to: "hello") == nil)
        #expect(base64.apply(.base64Encode, to: "hello") == nil)
        #expect(base64.apply(.upper, to: "aGVsbG8=") == nil)
        #expect(base64.apply(.pretty, to: "aGVsbG8=") == nil)
    }

    @Test func jsonOffersHiddenEncode() throws {
        let json = JSONFormat()
        let content = try #require(json.recognize(#"{"a":1}"#))
        let encode = try #require(content.operations.first { $0.operation == .base64Encode })
        #expect(encode.isShownByDefault == false)
        #expect(encode.preview == "eyJhIjoxfQ==")
        #expect(json.apply(.base64Encode, to: #"{"a":1}"#) == "eyJhIjoxfQ==")
        #expect(json.apply(.base64Decode, to: #"{"a":1}"#) == nil)
        #expect(json.apply(.base64Encode, to: "hello") == nil)
    }

    @Test func textOffersHiddenEncode() throws {
        let text = TextFormat()
        let content = try #require(text.recognize("hello"))
        let encode = try #require(content.operations.first { $0.operation == .base64Encode })
        #expect(encode.isShownByDefault == false)
        #expect(encode.preview == "aGVsbG8=")
        #expect(text.apply(.base64Encode, to: "hello") == "aGVsbG8=")
        #expect(text.apply(.base64Decode, to: "hello") == nil)
        #expect(text.apply(.base64Encode, to: "  ") == nil)
    }

    @Test func textOffersHiddenDecodeForWhatOnlyDecodes() throws {
        let text = TextFormat()
        let content = try #require(text.recognize("Zm9v"))
        #expect(content.operations.map(\.operation).suffix(2) == [.base64Decode, .base64Encode])
        let decode = try #require(content.operations.first { $0.operation == .base64Decode })
        #expect(decode.isShownByDefault == false)
        #expect(decode.preview == "foo")
        #expect(text.apply(.base64Decode, to: "Zm9v") == "foo")
        #expect(try #require(text.recognize("hello")).operations.allSatisfy { $0.operation != .base64Decode })
    }

    @Test func titlesAndWords() {
        #expect(ConverterOperation.base64Decode.title(format: "Base64") == "Decode from Base64")
        #expect(ConverterOperation.base64Encode.title(format: "JSON") == "Encode to Base64")
        #expect(ConverterOperation.base64Decode.words == ["unbase64", "unb64", "decode", "odkoduj"])
        #expect(ConverterOperation.base64Encode.words == ["base64", "b64", "encode", "zakoduj"])
    }

    @Test(arguments: [
        ("base64", [.base64Encode]), ("B64", [.base64Encode]), (" Base64 ", [.base64Encode]),
        ("decode", [.base64Decode]), ("unbase64", [.base64Decode]), ("UNB64", [.base64Decode]),
        ("ODKODUJ", [.base64Decode]),
        ("encode", [.base64Encode]), ("zakoduj", [.base64Encode]),
    ] as [(String, [ConverterOperation])])
    func wordsSelect(text: String, expected: [ConverterOperation]) {
        #expect(ConverterOperation.selected(by: text) == Set(expected))
    }

    @Test(arguments: ["ba", "bas", "base", "b6", "de", "dec", "enc", "unb", "od", "zak", "decodex"])
    func prefixesSelectNoBase64Operation(text: String) {
        let selected = ConverterOperation.selected(by: text) ?? []
        #expect(!selected.contains(.base64Decode) && !selected.contains(.base64Encode), "\(text)")
    }
}
