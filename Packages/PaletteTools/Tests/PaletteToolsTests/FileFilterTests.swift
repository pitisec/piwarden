import Foundation
import Testing
@testable import PaletteTools

private let home = "/Users/test"

private func filter(_ settings: FileSearchSettings = .default) -> FileFilter {
    FileFilter(settings: settings, homeDirectory: home)
}

@Test func expandsTildeAndDropsNestedFolders() {
    let f = filter(FileSearchSettings(includeFolders: ["~", "~/Dev", "/Volumes/Dane/"]))
    #expect(f.searchFolders == ["/Users/test", "/Volumes/Dane"])

    let nestedFirst = filter(FileSearchSettings(includeFolders: ["~/Dev", "/Users/TEST/", "relative/dir", "~other"]))
    #expect(nestedFirst.searchFolders == ["/Users/TEST"])
    #expect(nestedFirst.allows("/Users/test/a.txt"))
    #expect(!nestedFirst.allows("relative/dir/a.txt"))
}

@Test func onlyPathsInsideSearchFolders() {
    let f = filter(FileSearchSettings(includeFolders: ["~/Dev"]))
    #expect(f.allows("/Users/test/Dev/a.txt"))
    #expect(!f.allows("/Users/test/Devices/a.txt"))
    #expect(!f.allows("/Users/test/a.txt"))
    #expect(!f.allows("Dev/a.txt"))
}

@Test func excludedFolderHasABoundary() {
    let f = filter()
    #expect(!f.allows("/Users/test/Library/x.plist"))
    #expect(!f.allows("/Users/test/Library"))
    #expect(f.allows("/Users/test/Libraryx/y.txt"))
    #expect(!f.allows("/Users/test/library/x"))
}

@Test func excludedFolderAboveASearchFolderDoesNotHideIt() {
    let f = filter(FileSearchSettings(includeFolders: ["~", "~/Library/Mobile Documents"]))
    #expect(f.searchFolders == ["/Users/test"])
    #expect(!f.allows("/Users/test/Library/Mobile Documents/a.txt"))

    let only = filter(FileSearchSettings(includeFolders: ["~/Library/Mobile Documents"]))
    #expect(only.allows("/Users/test/Library/Mobile Documents/a.txt"))
}

@Test func patternsMatchAnyComponent() {
    let f = filter()
    #expect(!f.allows("/Users/test/p/node_modules/a/index.js"))
    #expect(!f.allows("/Users/test/p/app.LOG"))
    #expect(!f.allows("/Users/test/p/.DS_Store"))
    #expect(!f.allows("/Users/test/p/build/out.o"))
    #expect(f.allows("/Users/test/p/builder/out.o"))
    #expect(f.allows("/Users/test/p/catalog.txt"))
}

@Test func patternWildcards() {
    let f = filter(FileSearchSettings(excludePatterns: ["ra?ort*"]))
    #expect(!f.allows("/Users/test/raport-2026.pdf"))
    #expect(f.allows("/Users/test/rapport.pdf"))
    #expect(!f.allows("/Users/test/RA-ORT"))
    #expect(f.allows("/Users/test/xraport"))

    let middle = filter(FileSearchSettings(excludePatterns: ["a*b*c"]))
    #expect(!middle.allows("/Users/test/abc"))
    #expect(!middle.allows("/Users/test/a-b-b-c"))
    #expect(middle.allows("/Users/test/a-b-cd"))
}

@Test func patternWildcardsInTheName() {
    let star = filter(FileSearchSettings(excludePatterns: ["a*b"]))
    #expect(!star.allows("/Users/test/a*xb"))

    let log = filter(FileSearchSettings(excludePatterns: ["*.log"]))
    #expect(!log.allows("/Users/test/*foo.log"))

    let question = filter(FileSearchSettings(excludePatterns: ["a?c"]))
    #expect(!question.allows("/Users/test/a?c"))
    #expect(!question.allows("/Users/test/abc"))
}

@Test func hiddenBelowTheSearchFolder() {
    #expect(!filter().allows("/Users/test/.config/x"))
    #expect(!filter().allows("/Users/test/p/.env"))

    let shown = filter(FileSearchSettings(showHidden: true))
    #expect(shown.allows("/Users/test/.config/x"))
    #expect(shown.allows("/Users/test/p/.env"))

    let config = filter(FileSearchSettings(includeFolders: ["~/.config"]))
    #expect(config.allows("/Users/test/.config/x"))
    #expect(!config.allows("/Users/test/.config/.cache/y"))
}

@Test func decomposedNamesMatch() {
    let f = filter(FileSearchSettings(excludeFolders: ["~/Pobrane"]))
    #expect(!f.allows("/Users/test/Pobrane/Z\u{0307}o\u{0301}łw.txt"))
    #expect(!f.allows("/Users/test/a/z\u{0307}.log"))
    // Diacritics are not stripped: "Pobrané" is a different folder.
    #expect(f.allows("/Users/test/Pobrane\u{0301}/a.txt"))

    let composedPattern = filter(FileSearchSettings(excludePatterns: ["żółw*"]))
    #expect(!composedPattern.allows("/Users/test/Z\u{0307}o\u{0301}łw.txt"))
    #expect(composedPattern.allows("/Users/test/Zolw.txt"))

    let decomposedFolder = filter(FileSearchSettings(includeFolders: ["~/Z\u{0307}ycie"]))
    #expect(decomposedFolder.allows("/Users/test/życie/a.txt"))
}

@Test func realDirectoryTree() throws {
    let fileManager = FileManager.default
    let root = fileManager.temporaryDirectory
        .appending(path: "PaletteToolsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? fileManager.removeItem(at: root) }
    let files = [
        "Dev/app/node_modules/x.js", "Dev/app/main.swift", "Dev/.hidden/a.txt",
        "Library/a.plist", "notes.log", "Żółw.txt",
    ]
    for file in files {
        let url = root.appending(path: file, directoryHint: .notDirectory)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
    }

    let f = FileFilter(settings: .default, homeDirectory: root.path)
    let enumerator = try #require(fileManager.enumerator(atPath: root.path))
    var allowed: Set<String> = []
    while let relative = enumerator.nextObject() as? String {
        if f.allows(root.path + "/" + relative) { allowed.insert(relative) }
    }
    #expect(allowed == ["Dev", "Dev/app", "Dev/app/main.swift", "Żółw.txt"])
}

@Test func coveredFolders() {
    #expect(FileFilter.isCovered("/Users/test/Dev", by: "/Users/test", homeDirectory: home))
    #expect(FileFilter.isCovered("~/Dev", by: "~/Dev/", homeDirectory: home))
    #expect(FileFilter.isCovered("/Users/test", by: "~", homeDirectory: home))
    #expect(FileFilter.isCovered("/Users/test/Z\u{0307}ycie", by: "/USERS/test/życie", homeDirectory: home))
    #expect(!FileFilter.isCovered("/Users/test", by: "/Users/test/Dev", homeDirectory: home))
    #expect(!FileFilter.isCovered("/Users/test/Devices", by: "/Users/test/Dev", homeDirectory: home))
    #expect(!FileFilter.isCovered("Dev", by: "/", homeDirectory: home))
}
