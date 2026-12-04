import Foundation
import Synchronization
import Testing
@testable import PaletteTools

/// Runs `body` with a fresh temporary directory and removes it afterwards.
private func withTempDir(_ body: (URL) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory
        .appending(path: "LaunchBoxTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try body(dir)
}

/// Creates a fake bundle at `parent/relativePath`. `info == nil` leaves it without an Info.plist.
@discardableResult
private func makeApp(
    _ relativePath: String, in parent: URL, info: [String: String]? = [:]
) throws -> URL {
    let app = parent.appending(path: relativePath, directoryHint: .isDirectory)
    let contents = app.appending(path: "Contents", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    if let info {
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appending(path: "Info.plist", directoryHint: .notDirectory))
    }
    return app
}

private func makeDir(_ relativePath: String, in parent: URL) throws -> URL {
    let dir = parent.appending(path: relativePath, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

/// The file name without ".app": what the system reports when names are not localized.
private let fileDisplayName: @Sendable (URL) -> String = { $0.deletingPathExtension().lastPathComponent }

private func scanner(
    _ roots: [URL], extraApps: [URL] = [], maxDepth: Int = 2,
    displayName: @escaping @Sendable (URL) -> String = fileDisplayName,
    languages: [String] = []
) -> AppScanner {
    AppScanner(
        roots: roots, extraApps: extraApps, maxDepth: maxDepth, displayName: displayName,
        languages: languages)
}

@Test func findsAppsAtAllowedDepths() throws {
    try withTempDir { root in
        try makeApp("Zero.app", in: root)
        try makeApp("a/One.app", in: root)
        try makeApp("a/b/Two.app", in: root)
        try makeApp("a/b/c/Three.app", in: root)
        let apps = scanner([root]).scan()
        #expect(apps.map(\.name) == ["One", "Two", "Zero"])
        #expect(apps.map(\.path) == [
            root.path + "/a/One.app", root.path + "/a/b/Two.app", root.path + "/Zero.app",
        ])
        #expect(scanner([root], maxDepth: 0).scan().map(\.name) == ["Zero"])
    }
}

@Test func doesNotDescendIntoAppBundles() throws {
    try withTempDir { root in
        try makeApp("Outer.app", in: root)
        try makeApp("Outer.app/Contents/Helpers/Inner.app", in: root)
        try makeApp("Outer.app/Nested.app", in: root)
        #expect(scanner([root]).scan().map(\.name) == ["Outer"])
    }
}

@Test func doesNotDescendIntoOtherPackages() throws {
    try withTempDir { root in
        try makeApp("Kit.framework/Resources/Helper.app", in: root)
        try makeApp("Plug.bundle/Helper2.app", in: root)
        try makeApp("Photos.photoslibrary/Helper3.app", in: root)
        try makeApp("Folder v1.2/Dotted.app", in: root)
        #expect(scanner([root]).scan().map(\.name) == ["Dotted"])
    }
}

@Test func readsBundleIdentifier() throws {
    try withTempDir { root in
        try makeApp("Tool.app", in: root, info: ["CFBundleIdentifier": "com.example.tool"])
        #expect(scanner([root]).scan() == [
            AppEntry(path: root.path + "/Tool.app", name: "Tool", bundleID: "com.example.tool")
        ])
    }
}

@Test func appWithoutInfoPlistIsListedWithNilBundleID() throws {
    try withTempDir { root in
        try makeApp("Bare.app", in: root, info: nil)
        try makeApp("NoKey.app", in: root, info: ["CFBundleName": "NoKey"])
        let broken = try makeApp("Broken.app", in: root, info: nil)
        try Data("not a plist".utf8).write(to: broken.appending(path: "Contents/Info.plist"))
        let apps = scanner([root]).scan()
        #expect(apps.map(\.name) == ["Bare", "Broken", "NoKey"])
        #expect(apps.allSatisfy { $0.bundleID == nil })
    }
}

/// An iOS app on Apple silicon keeps its bundle in `Wrapper/` and has no `Contents/Info.plist`;
/// `WrappedBundle` links to the inner bundle.
@Test func wrappedIOSBundleInfoIsRead() throws {
    try withTempDir { root in
        let app = try makeDir("Pocket.app", in: root)
        let inner = try makeDir("Wrapper/PocketMobile.app", in: app)
        let info = [
            "CFBundleIdentifier": "com.example.pocket", "CFBundleName": "PocketMobile",
            "CFBundleDisplayName": "Pocket Reader",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: inner.appending(path: "Info.plist", directoryHint: .notDirectory))
        try FileManager.default.createSymbolicLink(
            atPath: app.path + "/WrappedBundle", withDestinationPath: "Wrapper/PocketMobile.app")

        #expect(scanner([root]).scan() == [
            AppEntry(
                path: root.path + "/Pocket.app", name: "Pocket",
                alternateNames: ["PocketMobile", "Pocket Reader"], bundleID: "com.example.pocket")
        ])
    }
}

/// The wrapped bundle is only a fallback: a bundle's own `Contents/Info.plist` wins.
@Test func ownInfoPlistWinsOverWrappedBundle() throws {
    try withTempDir { root in
        let app = try makeApp("Own.app", in: root, info: ["CFBundleIdentifier": "com.example.own"])
        let wrapped = try makeDir("WrappedBundle", in: app)
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "com.example.wrapped"], format: .xml, options: 0
        ).write(to: wrapped.appending(path: "Info.plist", directoryHint: .notDirectory))
        #expect(scanner([root]).scan().map(\.bundleID) == ["com.example.own"])
    }
}

@Test func localizedNameKeepsFileNameAsAlternate() throws {
    try withTempDir { root in
        try makeApp("Calculator.app", in: root, info: ["CFBundleIdentifier": "com.example.calc"])
        let apps = scanner([root], displayName: { _ in "Kalkulator" }).scan()
        #expect(apps.count == 1)
        #expect(apps.first?.name == "Kalkulator")
        #expect(apps.first?.alternateNames == ["Calculator"])
        #expect(apps.first?.path == root.path + "/Calculator.app")
    }
}

@Test func displayNameWithAppSuffixIsStripped() throws {
    try withTempDir { root in
        try makeApp("Calculator.app", in: root)
        try makeApp("Empty.app", in: root)
        let apps = scanner([root], displayName: { url in
            url.lastPathComponent == "Empty.app" ? ".app" : "Kalkulator.APP"
        }).scan()
        // A display name that is nothing but the suffix falls back to the file name.
        #expect(apps.map(\.name) == ["Empty", "Kalkulator"])
        #expect(apps.map(\.alternateNames) == [[], ["Calculator"]])
    }
}

@Test func alternateNamesCollectDistinctBundleNames() throws {
    try withTempDir { root in
        try makeApp("Code.app", in: root, info: [
            "CFBundleName": "Code", "CFBundleDisplayName": "Visual Studio Code",
        ])
        let apps = scanner([root], displayName: { _ in "Edytor" }).scan()
        #expect(apps.first?.alternateNames == ["Code", "Visual Studio Code"])
    }
}

@Test func alternateNamesExcludeDuplicatesOfName() throws {
    try withTempDir { root in
        try makeApp("Żółw.app", in: root, info: [
            "CFBundleName": "Żółw", "CFBundleDisplayName": "ZOLW",
        ])
        let apps = scanner([root]).scan()
        #expect(apps.first?.name == "Żółw")
        #expect(apps.first?.alternateNames == [])
    }
}

@Test func symlinkedBundleIsListedOnce() throws {
    try withTempDir { base in
        let first = try makeDir("first", in: base)
        let second = try makeDir("second", in: base)
        let real = try makeApp("Real.app", in: second, info: ["CFBundleIdentifier": "com.example.real"])
        try FileManager.default.createSymbolicLink(
            at: first.appending(path: "Alias.app"), withDestinationURL: real)
        try FileManager.default.createSymbolicLink(
            at: second.appending(path: "Other.app"), withDestinationURL: real)

        // The first path met in `roots` order wins, even when it is the link.
        let apps = scanner([first, second]).scan()
        #expect(apps.map(\.path) == [first.path + "/Alias.app"])
        #expect(apps.first?.bundleID == "com.example.real")

        let reversed = scanner([second, first]).scan()
        #expect(reversed.count == 1)
        #expect(reversed.first?.path.hasPrefix(second.path + "/") == true)
    }
}

@Test func symlinkedDirectoryIsFollowedOnce() throws {
    try withTempDir { base in
        let root = try makeDir("root", in: base)
        let outside = try makeDir("outside", in: base)
        try makeApp("Linked.app", in: outside)
        try FileManager.default.createSymbolicLink(
            at: root.appending(path: "link1"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(
            at: root.appending(path: "link2"), withDestinationURL: outside)
        // A link without the suffix that points at a bundle is an app, not a folder to enter.
        let hidden = try makeApp("store/Target.app", in: base)
        try makeApp("Contents/Inner.app", in: hidden)
        try FileManager.default.createSymbolicLink(
            at: root.appending(path: "Shortcut"), withDestinationURL: hidden)

        let apps = scanner([root]).scan()
        #expect(apps.map(\.name) == ["Linked", "Shortcut"])
        #expect(apps.map(\.path) == [root.path + "/link1/Linked.app", root.path + "/Shortcut"])

        // A root that is itself a link is scanned and reported under the path it was given as.
        let linkedRoot = base.appending(path: "rootlink", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: linkedRoot, withDestinationURL: outside)
        #expect(scanner([linkedRoot]).scan().map(\.path) == [linkedRoot.path + "/Linked.app"])
        #expect(scanner([linkedRoot]).watchedPaths == [linkedRoot.path])
    }
}

@Test func symlinkLoopTerminates() throws {
    try withTempDir { base in
        let a = try makeDir("a", in: base)
        try makeApp("Looped.app", in: a)
        try makeApp("sub/Deep.app", in: a)
        try FileManager.default.createSymbolicLink(at: a.appending(path: "loop"), withDestinationURL: a)
        try FileManager.default.createSymbolicLink(
            at: a.appending(path: "sub/up"), withDestinationURL: a)
        try FileManager.default.createSymbolicLink(
            at: a.appending(path: "dangling"), withDestinationURL: base.appending(path: "nowhere"))

        let apps = scanner([a], maxDepth: 50).scan()
        #expect(apps.map(\.path) == [a.path + "/sub/Deep.app", a.path + "/Looped.app"])
    }
}

@Test func unreadableAndMissingRootsAreSkipped() throws {
    try withTempDir { base in
        let missing = base.appending(path: "missing", directoryHint: .isDirectory)
        let locked = try makeDir("locked", in: base)
        try makeApp("Secret.app", in: locked)
        let good = try makeDir("good", in: base)
        try makeApp("Good.app", in: good)
        let lockedInside = try makeDir("inner", in: good)
        try makeApp("Secret2.app", in: lockedInside)

        let fm = FileManager.default
        // Registered before the permissions change and run even when something below fails
        // or throws, so the temporary directory can always be removed.
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: lockedInside.path)
        }
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: lockedInside.path)
        // The premise of the test: the directory really is unreadable (it is not for root).
        try #require((try? fm.contentsOfDirectory(atPath: locked.path)) == nil)

        let scanner = scanner([missing, locked, good])
        #expect(scanner.scan().map(\.path) == [good.path + "/Good.app"])
        #expect(scanner.watchedPaths == [locked.path, good.path])
    }
}

@Test func watchedPathsAreExistingRootDirectories() throws {
    try withTempDir { base in
        let dir = try makeDir("apps", in: base)
        let file = base.appending(path: "file", directoryHint: .notDirectory)
        try Data().write(to: file)
        let missing = base.appending(path: "missing", directoryHint: .isDirectory)
        let extra = try makeApp("extra/Extra.app", in: base)
        #expect(scanner([missing, file, dir], extraApps: [extra]).watchedPaths == [dir.path])
    }
}

@Test func hiddenDirectoriesAreSkipped() throws {
    try withTempDir { root in
        try makeApp(".hidden/Inside.app", in: root)
        try makeApp(".Hidden.app", in: root)
        try makeApp("visible/Shown.app", in: root)
        #expect(scanner([root]).scan().map(\.name) == ["Shown"])
    }
}

@Test func filesNamedLikeAppsAreIgnored() throws {
    try withTempDir { root in
        try Data().write(to: root.appending(path: "Fake.app", directoryHint: .notDirectory))
        try makeApp("Real.app", in: root)
        #expect(scanner([root]).scan().map(\.name) == ["Real"])
    }
}

@Test func resultIsSortedByNameThenPath() throws {
    try withTempDir { root in
        try makeApp("zebra.app", in: root)
        try makeApp("Łódź.app", in: root)
        try makeApp("alpha.app", in: root)
        try makeApp("Mango.app", in: root)
        try makeApp("b/Same.app", in: root)
        try makeApp("a/Same.app", in: root)
        let apps = scanner([root]).scan()
        // Normalized order: case and diacritics do not matter ("Łódź" sorts as "lodz").
        #expect(apps.map(\.name) == ["alpha", "Łódź", "Mango", "Same", "Same", "zebra"])
        #expect(apps.filter { $0.name == "Same" }.map(\.path) == [
            root.path + "/a/Same.app", root.path + "/b/Same.app",
        ])
    }
}

@Test func extraAppsAreIncluded() throws {
    try withTempDir { base in
        let root = try makeDir("root", in: base)
        try makeApp("InRoot.app", in: root)
        let extra = try makeApp("elsewhere/Extra.app", in: base, info: ["CFBundleIdentifier": "com.example.extra"])
        let missing = base.appending(path: "elsewhere/Gone.app", directoryHint: .isDirectory)
        let notApp = try makeDir("elsewhere/Folder", in: base)
        let duplicate = root.appending(path: "InRoot.app", directoryHint: .isDirectory)

        let apps = scanner([root], extraApps: [extra, missing, notApp, duplicate]).scan()
        #expect(apps == [
            AppEntry(path: extra.path, name: "Extra", bundleID: "com.example.extra"),
            AppEntry(path: root.path + "/InRoot.app", name: "InRoot"),
        ])
        #expect(apps.allSatisfy { !$0.path.hasSuffix("/") })
    }
}

@Test func defaultLocationsCoverSystemAndUserApplications() {
    #expect(AppScanner.defaultRoots(home: "/Users/tester").map(\.path) == [
        "/Applications", "/System/Applications", "/Users/tester/Applications",
        "/System/Library/CoreServices/Applications",
    ])
    #expect(AppScanner.defaultExtraApps.map(\.path) == ["/System/Library/CoreServices/Finder.app"])
}

/// A named pipe blocks whoever opens it for reading until a writer shows up.
@Test func infoPlistThatIsAPipeDoesNotStallTheScan() throws {
    try withTempDir { root in
        let app = try makeApp("Pipe.app", in: root, info: nil)
        let pipe = app.path + "/Contents/Info.plist"
        try #require(mkfifo(pipe, 0o600) == 0)
        // Reached through a symbolic link as well: the check looks at what the link points at.
        let linked = try makeApp("Linked.app", in: root, info: nil)
        try FileManager.default.createSymbolicLink(
            atPath: linked.path + "/Contents/Info.plist", withDestinationPath: pipe)

        let scanner = scanner([root])
        let found = Mutex<[AppEntry]?>(nil)
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            let apps = scanner.scan()
            found.withLock { $0 = apps }
            done.signal()
        }
        if done.wait(timeout: .now() + .seconds(10)) == .timedOut {
            // Lets the stuck readers go, so the scan thread ends and the directory can be removed.
            while done.wait(timeout: .now() + .milliseconds(50)) == .timedOut {
                let writer = open(pipe, O_WRONLY | O_NONBLOCK)
                if writer >= 0 { close(writer) }
            }
            Issue.record("the scan waited for a named pipe")
        }
        #expect(found.withLock { $0 } == [
            AppEntry(path: root.path + "/Linked.app", name: "Linked"),
            AppEntry(path: root.path + "/Pipe.app", name: "Pipe"),
        ])
    }
}

@Test func oversizedInfoPlistIsNotRead() throws {
    try withTempDir { root in
        try makeApp("Small.app", in: root, info: ["CFBundleIdentifier": "com.example.small"])
        try makeApp("Huge.app", in: root, info: [
            "CFBundleIdentifier": "com.example.huge", "CFBundleName": "Enormous",
            "Padding": String(repeating: "x", count: 1_048_576),
        ])
        #expect(scanner([root]).scan() == [
            AppEntry(path: root.path + "/Huge.app", name: "Huge"),
            AppEntry(path: root.path + "/Small.app", name: "Small", bundleID: "com.example.small"),
        ])
    }
}

/// Nothing is cached between scans: an application updated in place shows its new name.
@Test func changedInfoPlistIsReadAgainOnTheNextScan() throws {
    try withTempDir { root in
        let app = try makeApp("Tool.app", in: root, info: ["CFBundleDisplayName": "First Name"])
        let scanner = scanner([root])
        #expect(scanner.scan().map(\.alternateNames) == [["First Name"]])

        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleDisplayName": "Second Name"], format: .xml, options: 0
        ).write(to: app.appending(path: "Contents/Info.plist", directoryHint: .notDirectory))
        #expect(scanner.scan().map(\.alternateNames) == [["Second Name"]])
    }
}

/// The only test that reads the real system (read-only).
@Test func scansRealSystemApplications() {
    let system = URL(filePath: "/System/Applications", directoryHint: .isDirectory)
    let apps = AppScanner(roots: [system], extraApps: []).scan()
    let calculator = apps.first { $0.bundleID == "com.apple.calculator" }
    #expect(calculator != nil)
    #expect(calculator?.path == "/System/Applications/Calculator.app")
    #expect(calculator?.name.isEmpty == false)
    #expect(apps.allSatisfy { !$0.name.lowercased().hasSuffix(".app") })
}

// MARK: - Localized names

/// Writes `data` to `Contents/Resources/<relativePath>` of `app`.
private func writeResource(_ data: Data, _ relativePath: String, in app: URL) throws {
    let file = app.appending(path: "Contents/Resources/" + relativePath, directoryHint: .notDirectory)
    try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: file)
}

private func loctable(_ tables: [String: [String: String]]) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: tables, format: .binary, options: 0)
}

private func stringsFile(_ values: [String: String], format: PropertyListSerialization.PropertyListFormat) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList: values, format: format, options: 0)
}

@Test func loctableNamesAreAlternates() throws {
    try withTempDir { root in
        let app = try makeApp("Calculator.app", in: root, info: ["CFBundleName": "Calculator"])
        try writeResource(
            loctable(["pl": ["CFBundleDisplayName": "Kalkulator"], "de": ["CFBundleDisplayName": "Rechner"]]),
            "InfoPlist.loctable", in: app)
        let apps = scanner([root], languages: ["en", "pl"]).scan()
        #expect(apps.map(\.name) == ["Calculator"])
        #expect(apps[0].alternateNames == ["Kalkulator"])
    }
}

@Test func languageNotInTheListContributesNothing() throws {
    try withTempDir { root in
        let app = try makeApp("Calculator.app", in: root)
        try writeResource(
            loctable(["de": ["CFBundleDisplayName": "Rechner"]]), "InfoPlist.loctable", in: app)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Kalkulator"], format: .binary),
            "pl.lproj/InfoPlist.strings", in: app)
        #expect(scanner([root], languages: ["en", "fr"]).scan()[0].alternateNames.isEmpty)
        #expect(scanner([root], languages: []).scan()[0].alternateNames.isEmpty)
    }
}

@Test func lprojStringsAreReadInAllFormats() throws {
    try withTempDir { root in
        let values = ["CFBundleDisplayName": "Kalkulator", "CFBundleName": "Kalk"]
        let text = "/* x */\n\"CFBundleDisplayName\" = \"Kalkulator\";\n\"CFBundleName\" = \"Kalk\";\n"
        let utf16 = Data([0xFF, 0xFE]) + text.data(using: .utf16LittleEndian)!
        let variants: [(String, Data)] = [
            ("Binary", try stringsFile(values, format: .binary)),
            ("Utf8", Data(text.utf8)),
            ("Utf16", utf16),
        ]
        for (name, data) in variants {
            let app = try makeApp("\(name).app", in: root)
            try writeResource(data, "pl.lproj/InfoPlist.strings", in: app)
        }
        for app in scanner([root], languages: ["pl"]).scan() {
            #expect(app.alternateNames == ["Kalkulator", "Kalk"], "\(app.name)")
        }
    }
}

@Test func regionLanguageMatchesBareLproj() throws {
    try withTempDir { root in
        let app = try makeApp("Calc.app", in: root)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Kalkulator"], format: .binary),
            "pl.lproj/InfoPlist.strings", in: app)
        #expect(scanner([root], languages: ["pl-PL"]).scan()[0].alternateNames == ["Kalkulator"])
    }
}

@Test func moreSpecificCodeWinsAndEnglishMatchesEnglishLproj() throws {
    try withTempDir { root in
        let app = try makeApp("Calc.app", in: root)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Exact"], format: .binary),
            "pt-BR.lproj/InfoPlist.strings", in: app)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Bare"], format: .binary),
            "pt.lproj/InfoPlist.strings", in: app)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Calculator"], format: .binary),
            "English.lproj/InfoPlist.strings", in: app)
        let apps = scanner([root], languages: ["pt-BR", "en-GB"]).scan()
        #expect(apps[0].alternateNames == ["Exact", "Calculator"])
    }
}

@Test func underscoreLprojMatchesRegionLanguage() throws {
    try withTempDir { root in
        let app = try makeApp("Calc.app", in: root)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Kalkulator"], format: .binary),
            "pl_PL.lproj/InfoPlist.strings", in: app)
        #expect(scanner([root], languages: ["pl-PL"]).scan()[0].alternateNames == ["Kalkulator"])
    }
}

@Test func badLocalizationFilesLeaveTheBundleListed() throws {
    try withTempDir { root in
        let malformed = try makeApp("Malformed.app", in: root)
        try writeResource(Data("not a plist {{{".utf8), "InfoPlist.loctable", in: malformed)
        try writeResource(Data([0, 1, 2, 3]), "pl.lproj/InfoPlist.strings", in: malformed)

        let oversized = try makeApp("Oversized.app", in: root)
        try writeResource(
            Data(repeating: 0x20, count: 1_048_577), "pl.lproj/InfoPlist.strings", in: oversized)

        let fifo = try makeApp("Fifo.app", in: root)
        let fifoPath = fifo.path + "/Contents/Resources/InfoPlist.loctable"
        try FileManager.default.createDirectory(
            atPath: fifo.path + "/Contents/Resources", withIntermediateDirectories: true)
        #expect(mkfifo(fifoPath, 0o600) == 0)

        let apps = scanner([root], languages: ["pl"]).scan()
        #expect(apps.map(\.name) == ["Fifo", "Malformed", "Oversized"])
        #expect(apps.allSatisfy { $0.alternateNames.isEmpty })
    }
}

@Test func localizedNamesEqualAfterNormalizationAreNotDuplicated() throws {
    try withTempDir { root in
        let app = try makeApp("Calc.app", in: root, info: ["CFBundleName": "Kalkulator"])
        try writeResource(
            loctable([
                "pl": ["CFBundleDisplayName": "KALKULATOR", "CFBundleName": "Calc"],
                "de": ["CFBundleDisplayName": "kalkulator"],
            ]), "InfoPlist.loctable", in: app)
        let apps = scanner([root], languages: ["pl", "de"]).scan()
        // "Calc" is the file name, "Kalkulator" the Info.plist name; both come first.
        #expect(apps[0].alternateNames == ["Kalkulator"])
    }
}

@Test func wrappedBundleLocalizationsAreRead() throws {
    try withTempDir { root in
        let app = root.appending(path: "Wrapped.app", directoryHint: .isDirectory)
        let wrapped = app.appending(path: "Wrapper/Real.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: wrapped, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: app.appending(path: "Contents", directoryHint: .isDirectory), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: app.path + "/WrappedBundle", withDestinationPath: "Wrapper/Real.app")
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleName": "Wrapped"], format: .xml, options: 0)
            .write(to: wrapped.appending(path: "Info.plist"))
        try FileManager.default.createDirectory(
            at: wrapped.appending(path: "pl.lproj", directoryHint: .isDirectory), withIntermediateDirectories: true)
        try stringsFile(["CFBundleDisplayName": "Opakowana"], format: .binary)
            .write(to: wrapped.appending(path: "pl.lproj/InfoPlist.strings"))
        #expect(scanner([root], languages: ["pl"]).scan()[0].alternateNames == ["Opakowana"])
    }
}

/// Read-only check against a real system application.
@Test func systemCalculatorIsFoundByItsPolishName() throws {
    let calculator = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)
    try #require(FileManager.default.fileExists(atPath: calculator.path))
    let apps = AppScanner(
        roots: [], extraApps: [calculator], maxDepth: 0, displayName: fileDisplayName,
        languages: ["en", "pl"]
    ).scan()
    #expect(apps.count == 1)
    #expect(apps[0].alternateNames.contains("Kalkulator"))
}

@Test func lprojIsUsedWhenTheLoctableLacksTheLanguage() throws {
    try withTempDir { root in
        let app = try makeApp("Calc.app", in: root)
        try writeResource(
            loctable(["de": ["CFBundleDisplayName": "Rechner"]]), "InfoPlist.loctable", in: app)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Kalkulator"], format: .binary),
            "pl.lproj/InfoPlist.strings", in: app)
        #expect(scanner([root], languages: ["pl"]).scan()[0].alternateNames == ["Kalkulator"])
        // The loctable still wins for a language it has.
        #expect(scanner([root], languages: ["de"]).scan()[0].alternateNames == ["Rechner"])
    }
}

@Test func scriptAndRegionFormsOfALanguageAreTried() throws {
    try withTempDir { root in
        let script = try makeApp("Script.app", in: root)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Jian"], format: .binary),
            "zh_Hans.lproj/InfoPlist.strings", in: script)
        let region = try makeApp("Region.app", in: root)
        try writeResource(
            stringsFile(["CFBundleDisplayName": "Cn"], format: .binary),
            "zh_CN.lproj/InfoPlist.strings", in: region)
        let table = try makeApp("Table.app", in: root)
        try writeResource(
            loctable(["zh-Hans": ["CFBundleDisplayName": "Biao"]]), "InfoPlist.loctable", in: table)
        let apps = scanner([root], languages: ["zh-Hans-CN"]).scan()
        #expect(Dictionary(uniqueKeysWithValues: apps.map { ($0.name, $0.alternateNames) }) == [
            "Script": ["Jian"], "Region": ["Cn"], "Table": ["Biao"],
        ])
    }
}

@Test func oversizedLoctableAndPipeLprojAreIgnored() throws {
    try withTempDir { root in
        let big = try makeApp("Big.app", in: root)
        try writeResource(Data(repeating: 0x20, count: 1_048_577), "InfoPlist.loctable", in: big)
        let pipe = try makeApp("Pipe.app", in: root)
        try FileManager.default.createDirectory(
            atPath: pipe.path + "/Contents/Resources/pl.lproj", withIntermediateDirectories: true)
        #expect(mkfifo(pipe.path + "/Contents/Resources/pl.lproj/InfoPlist.strings", 0o600) == 0)
        let apps = scanner([root], languages: ["pl"]).scan()
        #expect(apps.map(\.name) == ["Big", "Pipe"])
        #expect(apps.allSatisfy { $0.alternateNames.isEmpty })
    }
}
