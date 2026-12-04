import Foundation
import Testing
@testable import PaletteTools

@Test func defaultsMatchTheUserDecision() {
    let settings = FileSearchSettings.default
    #expect(settings.includeFolders == ["~"])
    #expect(settings.excludeFolders == ["~/Library"])
    #expect(settings.excludePatterns == [
        "node_modules", ".git", ".build", "DerivedData", "Pods", "build", "*.log", "*.tmp", ".DS_Store",
    ])
    #expect(settings.showHidden == false)
    #expect(FileSearchSettings.maxListLength == 100)
    #expect(FileSearchSettings.default.sanitized() == .default)
}

@Test func decodesFieldByField() throws {
    let json = #"{"showHidden":"tak","excludePatterns":["*.bak"]}"#
    let settings = try JSONDecoder().decode(FileSearchSettings.self, from: Data(json.utf8))
    #expect(settings.showHidden == false)
    #expect(settings.excludePatterns == ["*.bak"])
    #expect(settings.includeFolders == FileSearchSettings.default.includeFolders)
    #expect(settings.excludeFolders == FileSearchSettings.default.excludeFolders)

    #expect(throws: (any Error).self) { try JSONDecoder().decode(FileSearchSettings.self, from: Data("7".utf8)) }
}

@Test func decodingIgnoresTheAnywhereMarker() throws {
    let json = #"{"showHidden":true,"anywhereMarker":"§"}"#
    let settings = try JSONDecoder().decode(FileSearchSettings.self, from: Data(json.utf8))
    #expect(settings == FileSearchSettings(showHidden: true))
}

@Test func encodesAndDecodesTheSame() throws {
    let settings = FileSearchSettings(includeFolders: ["~/Dev"], excludeFolders: [], excludePatterns: ["*.bak"], showHidden: true)
    let data = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(FileSearchSettings.self, from: data) == settings)
    #expect(!String(decoding: data, as: UTF8.self).contains("anywhereMarker"))
}

@Test func sanitizedTrimsDropsEmptyAndRepeated() {
    let messy = [" ~/Dev/ ", "", "~/Dev"]
    let settings = FileSearchSettings(
        includeFolders: messy, excludeFolders: messy, excludePatterns: messy, showHidden: true
    ).sanitized()
    #expect(settings.includeFolders == ["~/Dev"])
    #expect(settings.excludeFolders == ["~/Dev"])
    #expect(settings.excludePatterns == ["~/Dev"])
    #expect(settings.showHidden == true)

    let roots = FileSearchSettings(includeFolders: ["/", "~/", "  ~  ", "//", "/Volumes/Dane//"]).sanitized()
    #expect(roots.includeFolders == ["/", "~", "/Volumes/Dane"])

    let many = (0..<250).map { "/folder\($0)" }
    let long = FileSearchSettings(includeFolders: many, excludeFolders: many, excludePatterns: many).sanitized()
    #expect(long.includeFolders == Array(many.prefix(FileSearchSettings.maxListLength)))
    #expect(long.excludeFolders.count == FileSearchSettings.maxListLength)
    #expect(long.excludePatterns.count == FileSearchSettings.maxListLength)
}

@Test func emptyIncludeFallsBackToHome() {
    #expect(FileSearchSettings(includeFolders: []).sanitized().includeFolders == ["~"])
    #expect(FileSearchSettings(includeFolders: ["", "  "]).sanitized().includeFolders == ["~"])
    #expect(FileSearchSettings(excludeFolders: [], excludePatterns: []).sanitized().excludeFolders == [])
}
