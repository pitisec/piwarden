import Foundation
import Synchronization
import Testing
@testable import PaletteTools

private func query(_ text: String) -> ToolQuery { ToolQuery(prefix: nil, text: text) }

/// Opener that records its calls and answers `open` with a fixed result.
private final class FakeOpener: AppOpening {
    private let succeeds: Bool
    private let calls = Mutex<(opened: [String], revealed: [String])>(([], []))

    init(succeeds: Bool = true) { self.succeeds = succeeds }

    var opened: [String] { calls.withLock { $0.opened } }
    var revealed: [String] { calls.withLock { $0.revealed } }

    @MainActor func open(appAt path: String) async -> Bool {
        calls.withLock { $0.opened.append(path) }
        return succeeds
    }

    @MainActor func revealInFinder(path: String) {
        calls.withLock { $0.revealed.append(path) }
    }
}

/// A scripted scan: answers with the current list, counts its calls and can be held.
private final class FakeScan: Sendable {
    private let state: Mutex<(apps: [AppEntry], calls: Int, held: Bool)>
    private let released = DispatchSemaphore(value: 0)

    init(_ apps: [AppEntry]) { state = Mutex((apps, 0, false)) }

    var callCount: Int { state.withLock { $0.calls } }

    func setApps(_ apps: [AppEntry]) { state.withLock { $0.apps = apps } }

    /// Scans that start from now on block until `release()`.
    func hold() { state.withLock { $0.held = true } }

    /// Lets the one blocked scan finish; later scans do not block.
    func release() {
        state.withLock { $0.held = false }
        released.signal()
    }

    /// The list is read when the scan starts, as a real scan would see the disk then.
    func run() -> [AppEntry] {
        let (apps, held) = state.withLock { state in
            state.calls += 1
            return (state.apps, state.held)
        }
        if held { released.wait() }
        return apps
    }
}

private func waitUntil(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition(), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(2))
    }
    try #require(condition(), "condition not met before the deadline")
}

private func app(_ path: String, _ name: String, alt: [String] = []) -> AppEntry {
    AppEntry(path: path, name: name, alternateNames: alt)
}

private let t0 = Date(timeIntervalSince1970: 1_000_000)

private func tool(
    _ scan: FakeScan, opener: FakeOpener = FakeOpener(), usage: any UsageStore = InMemoryUsageStore(),
    maxResults: Int = 8
) -> AppsTool {
    AppsTool(opener: opener, usage: usage, maxResults: maxResults, homeDirectory: "/Users/tester", now: { t0 }) {
        scan.run()
    }
}

/// The rows for `text` typed without a prefix.
private func rows(_ apps: AppsTool, _ text: String) async -> [ToolResult] {
    await apps.results(for: query(text)).rows
}

/// The ranked matches for `text`, without usage: their scores.
private func scores(_ apps: AppsTool, _ text: String) -> [Double] {
    apps.ranked(for: text, boosts: [:]).map(\.score)
}

@Suite struct AppsToolTests {
    private let calculator = app(
        "/System/Applications/Calculator.app", "Kalkulator", alt: ["Calculator"])

    @Test func describesItself() {
        let apps = tool(FakeScan([]))
        #expect(apps.id == "apps")
        #expect(apps.prefixes.isEmpty)
        #expect(apps.answersWithoutPrefix)
        #expect(apps.symbol == "square.grid.2x2")
        #expect(!apps.name.isEmpty)
        #expect(!apps.summary.isEmpty)
    }

    @Test func firstQueryWaitsForTheFirstScan() async {
        let scan = FakeScan([calculator])
        let apps = tool(scan)
        #expect(apps.appCount == 0)
        #expect(scan.callCount == 0)
        #expect(await rows(apps, "kalk").map(\.title) == ["Kalkulator"])
        #expect(scan.callCount == 1)
        // The index is kept: later queries do not scan again.
        #expect(await rows(apps, "calc").count == 1)
        #expect(scan.callCount == 1)
    }

    @Test func emptyQueryReturnsNothing() async {
        let scan = FakeScan([calculator])
        let apps = tool(scan)
        #expect(await rows(apps, "").isEmpty)
        #expect(await rows(apps, "   ").isEmpty)
        #expect(scan.callCount == 0)
    }

    @Test func prefixedQueryGivesNoRows() async {
        let scan = FakeScan([calculator])
        let apps = tool(scan)
        let section = await apps.results(for: ToolQuery(prefix: "clip", text: "kalk"))
        #expect(section.rows.isEmpty)
        #expect(!section.title.isEmpty)
        #expect(scan.callCount == 0)
    }

    @Test func findsAppByLocalizedAlternateName() async {
        let english = app(
            "/System/Applications/Calculator.app", "Calculator", alt: ["Kalkulator"])
        let apps = tool(FakeScan([english, app("/Applications/Mapy.app", "Mapy")]))
        #expect(await rows(apps, "kalk").map(\.title) == ["Calculator"])
    }

    @Test func findsAppByDisplayName() async throws {
        let apps = tool(FakeScan([calculator, app("/Applications/Mapy.app", "Mapy")]))
        let found = await rows(apps, "kalk")
        #expect(found.count == 1)
        let row = try #require(found.first)
        #expect(row.id == "/System/Applications/Calculator.app")
        #expect(row.title == "Kalkulator")
        #expect(row.subtitle == "/System/Applications")
        #expect(row.symbol == "app")
        #expect(row.filePath == "/System/Applications/Calculator.app")
        #expect(row.returnTitle == String(localized: "Open", bundle: .module))
        #expect(row.alternate?.title == String(localized: "Show in Finder", bundle: .module))
        #expect(row.perform != nil)
        #expect(scores(apps, "kalk") == [FuzzyMatcher.score("kalk", in: "Kalkulator")])
    }

    @Test func findsAppByAlternateName() async throws {
        let apps = tool(FakeScan([calculator, app("/Applications/Mapy.app", "Mapy")]))
        let found = await rows(apps, "calc")
        #expect(found.map(\.id) == ["/System/Applications/Calculator.app"])
        #expect(found.first?.title == "Kalkulator")
        let alternateScore = try #require(FuzzyMatcher.score("calc", in: "Calculator"))
        #expect(scores(apps, "calc") == [alternateScore * 0.9])
    }

    @Test func matchingIgnoresCaseAndDiacritics() async {
        let apps = tool(FakeScan([app("/Applications/Zdjęcia.app", "Zdjęcia")]))
        #expect(await rows(apps, "ZDJEC").map(\.title) == ["Zdjęcia"])
    }

    @Test func displayNameMatchOutranksAlternateNameMatch() async {
        let apps = tool(FakeScan([
            app("/System/Applications/Notes.app", "Notatki", alt: ["Notes"]),
            app("/Applications/Notes.app", "Notes"),
        ]))
        #expect(await rows(apps, "notes").map(\.title) == ["Notes", "Notatki"])
        #expect(scores(apps, "notes") == [1.0, 0.9])
    }

    @Test func bestOfAnAppsNamesGivesItsScore() async {
        // The alternate name matches far better than the display name, even after the penalty.
        let apps = tool(FakeScan([app("/Applications/T.app", "Some Text Editor", alt: ["Ste"])]))
        await apps.reload()
        #expect(scores(apps, "ste") == [0.9])
    }

    @Test func sameNameInTwoPlacesGivesTwoDistinctRows() async {
        let apps = tool(FakeScan([
            app("/Applications/Old/Xcode.app", "Xcode"),
            app("/Applications/Xcode.app", "Xcode"),
        ]))
        let found = await rows(apps, "xcode")
        // Equal score and name: ordered by path.
        #expect(found.map(\.id) == ["/Applications/Old/Xcode.app", "/Applications/Xcode.app"])
        #expect(found.map(\.subtitle) == ["/Applications/Old", "/Applications"])
    }

    @Test func subtitleAbbreviatesHomeDirectory() async {
        let apps = tool(FakeScan([
            app("/Users/tester/Applications/Sub/Alfa.app", "Alfa"),
            app("/Users/tester/Beta.app", "Beta"),
            app("/Users/tester2/Applications/Gamma.app", "Gamma"),
            app("/Applications/Delta.app", "Delta"),
            app("/Epsilon.app", "Epsilon"),
        ]))
        var subtitles: [String: String?] = [:]
        for name in ["alfa", "beta", "gamma", "delta", "epsilon"] {
            subtitles[name] = await rows(apps, name).first?.subtitle
        }
        #expect(subtitles == [
            "alfa": "~/Applications/Sub", "beta": "~", "gamma": "/Users/tester2/Applications",
            "delta": "/Applications", "epsilon": "/",
        ])
    }

    @Test func subtitleUsesRealHomeDirectoryByDefault() async {
        let home = RealHome.path
        let apps = AppsTool(opener: FakeOpener(), usage: InMemoryUsageStore()) {
            [app(home + "/Applications/Alfa.app", "Alfa")]
        }
        #expect(await rows(apps, "alfa").first?.subtitle == "~/Applications")
    }

    @Test func returnsAtMostMaxResultsBestFirst() async {
        // "App x" ... "App xxx…" all match "app"; longer names score lower.
        let entries = (1...30).map { number in
            let name = "App " + String(repeating: "x", count: number)
            return app("/Applications/\(name).app", name)
        }
        let apps = tool(FakeScan(entries.shuffled()), maxResults: 8)
        let found = await rows(apps, "app")
        #expect(apps.appCount == 30)
        #expect(found.map(\.title) == entries.prefix(8).map(\.name))
        let scored = scores(apps, "app")
        #expect(scored == scored.sorted(by: >))
        #expect(Set(scored).count == 8)
    }

    @Test func equalScoresAreOrderedByNameThenPath() async {
        let entries = [
            app("/Applications/B/Tool.app", "Tool"),
            app("/Applications/A/Tool.app", "Tool"),
            app("/Applications/Tooz.app", "Tooz"),
            app("/Applications/Tooa.app", "Tooa"),
        ]
        let apps = tool(FakeScan(entries), maxResults: 3)
        #expect(await rows(apps, "too").map(\.id) == [
            "/Applications/Tooa.app", "/Applications/A/Tool.app", "/Applications/B/Tool.app",
        ])
    }

    @Test func usageBoostLiftsAPickedApp() async {
        let usage = InMemoryUsageStore()
        let apps = tool(FakeScan([app("/Applications/Tea.app", "Tea"), app("/Applications/Tex.app", "Tex")]), usage: usage)
        // Equal scores: by name.
        #expect(await rows(apps, "te").map(\.title) == ["Tea", "Tex"])
        await usage.record(query: "te", resultID: "/Applications/Tex.app", at: t0)
        #expect(await rows(apps, "te").map(\.title) == ["Tex", "Tea"])
        // A query that continues the picked one is lifted too.
        #expect(await rows(apps, "tex").map(\.title) == ["Tex"])
    }

    @Test func performRecordsUsage() async throws {
        let usage = InMemoryUsageStore()
        let apps = tool(FakeScan([calculator]), usage: usage)
        let row = try #require(await rows(apps, "kalk").first)
        let perform = try #require(row.perform)
        #expect(await perform() == .dismiss(flash: nil))
        let boost = await usage.boosts(forQuery: "kalk", now: t0)["/System/Applications/Calculator.app"] ?? 0
        #expect(boost > 0)
    }

    @Test func openActionOpensAndDismisses() async throws {
        let opener = FakeOpener()
        let scan = FakeScan([calculator])
        let apps = tool(scan, opener: opener)
        let row = try #require(await rows(apps, "kalk").first)
        let perform = try #require(row.perform)
        #expect(await perform() == .dismiss(flash: nil))
        #expect(opener.opened == ["/System/Applications/Calculator.app"])
        #expect(opener.revealed.isEmpty)
        #expect(scan.callCount == 1)
    }

    @Test func failedOpenStillDismissesAndTriggersReload() async throws {
        let opener = FakeOpener(succeeds: false)
        let scan = FakeScan([calculator])
        let apps = tool(scan, opener: opener)
        let row = try #require(await rows(apps, "kalk").first)
        let perform = try #require(row.perform)

        // The application is gone; the next scan is held, so the action cannot wait for it.
        scan.setApps([])
        scan.hold()
        #expect(await perform() == .dismiss(flash: nil))
        #expect(opener.opened == ["/System/Applications/Calculator.app"])
        try await waitUntil { scan.callCount == 2 }
        #expect(apps.appCount == 1)

        scan.release()
        try await waitUntil { apps.appCount == 0 }
        #expect(await rows(apps, "kalk").isEmpty)
        #expect(scan.callCount == 2)
    }

    @Test func revealActionRevealsInFinder() async throws {
        let opener = FakeOpener()
        let apps = tool(FakeScan([calculator]), opener: opener)
        let row = try #require(await rows(apps, "kalk").first)
        let reveal = try #require(row.alternate)
        #expect(await reveal.perform() == .dismiss(flash: nil))
        #expect(opener.revealed == ["/System/Applications/Calculator.app"])
        #expect(opener.opened.isEmpty)
    }

    @Test func toolsDidOpenScansOnce() async throws {
        let scan = FakeScan([calculator])
        let apps = tool(scan)
        apps.toolsDidOpen()
        apps.toolsDidOpen()
        try await waitUntil { apps.appCount == 1 }
        apps.toolsDidOpen()
        try await Task.sleep(for: .milliseconds(50))
        #expect(scan.callCount == 1)
        #expect(await rows(apps, "kalk").count == 1)
        #expect(scan.callCount == 1)
    }

    @Test func reloadReplacesIndex() async {
        let scan = FakeScan([calculator])
        let apps = tool(scan)
        await apps.reload()
        #expect(await rows(apps, "kalk").count == 1)

        scan.setApps([app("/Applications/Mapy.app", "Mapy"), app("/Applications/Poczta.app", "Poczta")])
        await apps.reload()
        #expect(apps.appCount == 2)
        #expect(await rows(apps, "kalk").isEmpty)
        #expect(await rows(apps, "mapy").map(\.title) == ["Mapy"])
    }

    @Test func concurrentReloadsCoalesce() async throws {
        let scan = FakeScan([calculator])
        let apps = tool(scan)
        scan.hold()
        async let first: Void = apps.reload()
        try await waitUntil { scan.callCount == 1 }

        // Both arrive while the first scan runs: together they earn one more scan.
        scan.setApps([app("/Applications/Mapy.app", "Mapy")])
        async let second: Void = apps.reload()
        async let third: Void = apps.reload()
        try await waitUntil { apps.queuedReloadCount == 2 }
        #expect(scan.callCount == 1)

        scan.release()
        _ = await (first, second, third)
        #expect(scan.callCount == 2)
        // The late requests returned only after the scan that saw their change.
        #expect(await rows(apps, "mapy").map(\.title) == ["Mapy"])
        #expect(apps.queuedReloadCount == 0)

        // Nothing is left over: the next reload scans exactly once more.
        await apps.reload()
        #expect(scan.callCount == 3)
    }

    @Test func searchDuringReloadUsesPreviousIndex() async throws {
        let scan = FakeScan([calculator])
        let apps = tool(scan)
        await apps.reload()

        scan.setApps([app("/Applications/Mapy.app", "Mapy")])
        scan.hold()
        async let reloading: Void = apps.reload()
        try await waitUntil { scan.callCount == 2 }
        #expect(await rows(apps, "kalk").map(\.title) == ["Kalkulator"])
        #expect(await rows(apps, "mapy").isEmpty)
        #expect(apps.appCount == 1)

        scan.release()
        await reloading
        #expect(await rows(apps, "kalk").isEmpty)
        #expect(await rows(apps, "mapy").map(\.title) == ["Mapy"])
    }
}
