import Testing
@testable import PaletteTools

struct SpotlightFileSearchTests {
    @Test func fragmentsFromTheStartOrAnywhere() {
        #expect(SpotlightFileSearch.queryString(for: NamePattern(fragments: ["rap", "mies"], anywhere: false))
            == #"kMDItemFSName == "rap*mies*"cd"#)
        #expect(SpotlightFileSearch.queryString(for: .contains("ortmies")) == #"kMDItemFSName == "*ortmies*"cd"#)
    }

    @Test func specialCharactersAreEscaped() {
        #expect(SpotlightFileSearch.queryString(for: .contains(#"a"b\c?d"#)) == #"kMDItemFSName == "*a\"b\\c\?d*"cd"#)
    }

    @Test func kindAddsAFolderCondition() {
        let pattern = NamePattern.parse("rap")
        #expect(SpotlightFileSearch.queryString(for: pattern, kind: .files)
            == #"kMDItemFSName == "rap*"cd && kMDItemContentTypeTree != "public.folder""#)
        #expect(SpotlightFileSearch.queryString(for: pattern, kind: .folders)
            == #"kMDItemFSName == "rap*"cd && kMDItemContentTypeTree == "public.folder""#)
    }
}
