import Foundation
import Testing
@testable import PaletteTools

private func pattern(_ fragments: [String], anywhere: Bool) -> NamePattern {
    NamePattern(fragments: fragments, anywhere: anywhere)
}

struct NamePatternTests {
    @Test func spacesSplitFragmentsFromTheStart() {
        #expect(NamePattern.parse("rap mies") == pattern(["rap", "mies"], anywhere: false))
        #expect(NamePattern.parse("rap*mies") == pattern(["rap", "mies"], anywhere: false))
        #expect(NamePattern.parse("port") == pattern(["port"], anywhere: false))
    }

    @Test func leadingStarMeansAnywhere() {
        #expect(NamePattern.parse("*ortmies") == pattern(["ortmies"], anywhere: true))
        #expect(NamePattern.parse(" * port  mies ") == pattern(["port", "mies"], anywhere: true))
        #expect(NamePattern.parse("⎵x") == pattern(["⎵x"], anywhere: false))
    }

    @Test func onlyStarsIsEmpty() {
        #expect(NamePattern.parse("* *").isEmpty)
        #expect(NamePattern.parse("").isEmpty)
        #expect(!NamePattern.parse("a").isEmpty)
    }

    @Test func containsKeepsTheWholeText() {
        #expect(NamePattern.contains("a b") == pattern(["a b"], anywhere: true))
    }
}
