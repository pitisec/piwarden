import Foundation
import Testing
@testable import PaletteTools

@Suite struct Base64TextTests {
    @Test(arguments: [("hello", "aGVsbG8="), ("zażółć\n", "emHFvMOzxYLEhwo="), ("", "")])
    func encode(text: String, expected: String) {
        #expect(Base64Text.encode(text) == expected)
    }

    @Test(arguments: [
        ("aGVsbG8=", "hello"), ("aGVsbG8", "hello"), ("emHFvMOzxYLEhwo=", "zażółć\n"),
        ("fn5+Pz8/", "~~~???"), ("fn5-Pz8_", "~~~???"), ("  aGVs\nbG8=\n", "hello"),
    ])
    func decode(text: String, expected: String) {
        #expect(Base64Text.decode(text) == expected)
    }

    @Test func decodeWrappedLines() {
        let original = String(repeating: "ab", count: 60)
        let encoded = Base64Text.encode(original)
        var lines: [String] = []
        var rest = Substring(encoded)
        while !rest.isEmpty {
            lines.append(String(rest.prefix(76)))
            rest = rest.dropFirst(76)
        }
        #expect(lines.count > 1)
        #expect(Base64Text.decode(lines.joined(separator: "\n")) == original)
    }

    @Test(arguments: [
        "test", "abcd", "hello", "user", "Zażółć", "abc", "aGVsbG8=x", "fn5+Pz8_", "a===",
        "/9j/4AAQ", "AAEC", "   ", "", "aGVsb", "aGVsbG8==",
    ])
    func notBase64(text: String) {
        #expect(Base64Text.decode(text) == nil)
    }

    /// Words and a short SHA that strictly decode to text (3-5 bytes) but carry no Base64 signal.
    static let plainWordsThatDecode = [
        "file", "edit", "User", "List", "Type", "With", "MENU", "SEND", "Window", "encode", "STRING", "46aad14",
    ]

    @Test(arguments: plainWordsThatDecode)
    func plainWordsDecodeOnlyOnRequest(text: String) {
        #expect(Base64Text.decode(text) != nil, "\(text) is expected to pass the decode rules")
        #expect(Base64Text.decodeRecognized(text) == nil, "\(text)")
    }

    @Test(arguments: [
        ("aGVsbG8=", "hello"), ("aGVsbG8gd29ybGQ=", "hello world"), ("aGk=", "hi"), ("b2s=", "ok"),
        ("0L/RgNC40LLQtdGC", "привет"), ("5pel5pys6Kqe", "日本語"),
    ])
    func recognizedAutomatically(text: String, expected: String) {
        #expect(Base64Text.decodeRecognized(text) == expected)
    }

    @Test func wrappedLinesAreRecognizedAutomatically() {
        let original = String(repeating: "ab", count: 60)
        let encoded = Base64Text.encode(original)
        let wrapped = stride(from: 0, to: encoded.count, by: 76).map { start in
            String(encoded.dropFirst(start).prefix(76))
        }.joined(separator: "\n")
        #expect(Base64Text.decodeRecognized(wrapped) == original)
    }

    @Test func largeProseIsRejectedQuickly() {
        let prose = "Ala, ma kota. " + String(repeating: "x", count: 1_000_000)
        let clock = ContinuousClock()
        let elapsed = clock.measure { #expect(Base64Text.decode(prose) == nil) }
        #expect(elapsed < .milliseconds(20))
    }
}
