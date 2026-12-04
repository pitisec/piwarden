import Testing
@testable import PaletteTools

@Test func nonSubsequenceDoesNotMatch() { #expect(FuzzyMatcher.score("xyz", in: "Safari") == nil) }
@Test func emptyPatternDoesNotMatch()   { #expect(FuzzyMatcher.score("", in: "Safari") == nil) }
@Test func isCaseInsensitive()          { #expect(FuzzyMatcher.score("SAF", in: "safari") != nil) }
@Test func ignoresDiacriticsIncludingL() {
    #expect(FuzzyMatcher.score("zolw", in: "Żółw") != nil)
    #expect(FuzzyMatcher.score("żółw", in: "Zolw") != nil)
}
@Test func matchesWordInitials() { #expect(FuzzyMatcher.score("vsc", in: "Visual Studio Code") != nil) }
@Test func exactMatchScoresOne() { #expect(FuzzyMatcher.score("safari", in: "Safari") == 1.0) }
@Test func scoresStayInUnitRange() throws {
    for (p, c) in [("a", "Safari"), ("vsc", "Visual Studio Code"), ("s", "S")] {
        let s = try #require(FuzzyMatcher.score(p, in: c)); #expect(s > 0 && s <= 1)
    }
}
@Test func prefixBeatsScattered() throws {
    let a = try #require(FuzzyMatcher.score("saf", in: "Safari"))
    let b = try #require(FuzzyMatcher.score("saf", in: "Disk Usage Finder"))
    #expect(a > b)
}
@Test func wordInitialsBeatMidWordLetters() throws {
    let a = try #require(FuzzyMatcher.score("vsc", in: "Visual Studio Code"))
    let b = try #require(FuzzyMatcher.score("vsc", in: "Savescreen"))
    #expect(a > b)
}
@Test func shorterCandidateWinsOnEqualPrefix() throws {
    let a = try #require(FuzzyMatcher.score("not", in: "Notes"))
    let b = try #require(FuzzyMatcher.score("not", in: "Notification Center"))
    #expect(a > b)
}

// MARK: - Result contract

@Test func nonExactMatchesStayBelowOne() throws {
    for (p, c) in [("final cut pr", "Final Cut Pro"), ("a b", "a b c"), ("ab", "abc"), ("a-b-", "a-b-c"), ("fcp", "F C P!")] {
        let s = try #require(FuzzyMatcher.score(p, in: c))
        #expect(s > 0 && s < 1, "\(p) in \(c) scored \(s)")
    }
}

// MARK: - Word boundaries from the original text

@Test func camelCaseTransitionStartsAWord() throws {
    let powerPoint = try #require(FuzzyMatcher.score("pp", in: "PowerPoint"))
    let happy = try #require(FuzzyMatcher.score("pp", in: "Happy"))
    #expect(powerPoint > happy)
    let quickTime = try #require(FuzzyMatcher.score("qt", in: "QuickTime Player"))
    let aqt = try #require(FuzzyMatcher.score("qt", in: "Aqt"))
    #expect(quickTime > aqt)
}

@Test func letterDigitTransitionStartsAWord() throws {
    let digit = try #require(FuzzyMatcher.score("s3", in: "Sol3"))
    let midWord = try #require(FuzzyMatcher.score("sl", in: "Soal"))
    #expect(digit > midWord)
    let letter = try #require(FuzzyMatcher.score("4k", in: "44k"))
    let midNumber = try #require(FuzzyMatcher.score("45", in: "445"))
    #expect(letter > midNumber)
    let afterDigit = try #require(FuzzyMatcher.score("3d", in: "3x9d"))
    let afterLetter = try #require(FuzzyMatcher.score("3d", in: "3xyd"))
    #expect(afterDigit > afterLetter)
}

// MARK: - Normalization

@Test func foldsLettersThatHaveNoDecomposition() {
    #expect(FuzzyMatcher.score("o", in: "Øl") != nil)
    #expect(FuzzyMatcher.score("lodz", in: "ŁÓDŹ") == 1.0)
    #expect(FuzzyMatcher.score("d", in: "Đà") != nil)
    #expect(FuzzyMatcher.score("aeble", in: "Æble") == 1.0)
    #expect(FuzzyMatcher.score("oeuvre", in: "Œuvre") == 1.0)
    #expect(FuzzyMatcher.score("strasse", in: "Straße") == 1.0)
    #expect(FuzzyMatcher.normalize("Łódź Øl ß") == "lodz ol ss")
}

@Test func foldsWidth() {
    #expect(FuzzyMatcher.score("abc", in: "ＡＢＣ") == 1.0)
}

@Test func boundariesStayAlignedWhenFoldingChangesLength() throws {
    // "ß" folds to two scalars; the camelCase boundary must still land on "B".
    let expanded = try #require(FuzzyMatcher.score("xb", in: "ßßxB"))
    let plain = try #require(FuzzyMatcher.score("xb", in: "ssssxB"))
    #expect(expanded == plain)
    let boundary = try #require(FuzzyMatcher.score("b", in: "ßßxB"))
    let noBoundary = try #require(FuzzyMatcher.score("b", in: "ßßxb"))
    #expect(boundary > noBoundary)
}

// MARK: - Long candidates

@Test func onlyTheFirst256ScalarsOfACandidateAreMatched() throws {
    let long = String(repeating: "a", count: 256) + "z"
    #expect(FuzzyMatcher.score("z", in: long) == nil)
    #expect(FuzzyMatcher.score("a", in: long) != nil)
    // Equal to the matched part, but not to the whole candidate: not an exact match.
    let head = try #require(FuzzyMatcher.score(String(repeating: "a", count: 256), in: long))
    #expect(head < 1)
}

@Test func patternLongerThanTheCapMatchesOnlyTheWholeCandidate() {
    let long = String(repeating: "a", count: 256) + "Łódź" + String(repeating: "b", count: 40)
    #expect(FuzzyMatcher.score(long, in: long) == 1.0)
    #expect(FuzzyMatcher.score(long.uppercased(), in: long) == 1.0)
    // Same length, different text past the cap.
    let other = String(repeating: "a", count: 256) + "Łódź" + String(repeating: "b", count: 39) + "c"
    #expect(FuzzyMatcher.score(other, in: long) == nil)
    // Longer than the cap but shorter or longer than the candidate.
    #expect(FuzzyMatcher.score(String(long.dropLast()), in: long) == nil)
    #expect(FuzzyMatcher.score(long + "b", in: long) == nil)
}

@Test func equalLengthSubsequenceIsAnExactMatch() {
    let pattern = FuzzyMatcher.Pattern("zażółć gęślą")
    #expect(FuzzyMatcher.score(pattern, in: FuzzyMatcher.Candidate("Zazolc Gesla")) == 1.0)
    #expect(FuzzyMatcher.score(pattern, in: FuzzyMatcher.Candidate("Zazolc Geslb")) == nil)
    let full = String(repeating: "x", count: 256)
    #expect(FuzzyMatcher.score(full, in: full) == 1.0)
}

// MARK: - Prepared types

@Test func preparedTypesScoreLikeTheStringConvenience() {
    let pattern = FuzzyMatcher.Pattern("VSC")
    for text in ["Visual Studio Code", "Savescreen", "vsc", "Safari", ""] {
        #expect(FuzzyMatcher.score(pattern, in: FuzzyMatcher.Candidate(text)) == FuzzyMatcher.score("VSC", in: text))
    }
}

@Test func emptyPreparedPatternNeverMatches() {
    #expect(FuzzyMatcher.Pattern("").isEmpty)
    #expect(!FuzzyMatcher.Pattern("a").isEmpty)
    #expect(FuzzyMatcher.score(FuzzyMatcher.Pattern(""), in: FuzzyMatcher.Candidate("Safari")) == nil)
    #expect(FuzzyMatcher.score(FuzzyMatcher.Pattern(""), in: FuzzyMatcher.Candidate("")) == nil)
}
