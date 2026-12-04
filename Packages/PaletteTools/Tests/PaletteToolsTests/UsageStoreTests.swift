import Foundation
import Testing
@testable import PaletteTools

private let t0 = Date(timeIntervalSince1970: 1_000_000)
private let day: TimeInterval = 86_400

/// What the shared semantics tests need from a store.
protocol InspectableUsageStore: UsageStore {
    var entryCount: Int { get async }
}

extension InMemoryUsageStore: InspectableUsageStore {}
extension JSONUsageStore: InspectableUsageStore {}

/// Every `UsageStore` implementation; the semantics tests run once per case.
enum StoreKind: CaseIterable, Sendable {
    case inMemory, json

    /// Runs `body` on a fresh, empty store and cleans up whatever backs it.
    func withStore(_ body: (any InspectableUsageStore) async throws -> Void) async throws {
        switch self {
        case .inMemory:
            try await body(InMemoryUsageStore())
        case .json:
            let directory = try TemporaryDirectory()
            try await body(JSONUsageStore(fileURL: directory.url.appendingPathComponent("usage.json")))
        }
    }
}

/// A unique directory under the system temp directory, removed when the value goes away.
final class TemporaryDirectory: Sendable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("palette-tools-usage-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

private func boost(_ store: any UsageStore, query: String, resultID: String, now: Date) async -> Double {
    await store.boosts(forQuery: query, now: now)[resultID] ?? 0
}

@Test(arguments: StoreKind.allCases)
func unknownResultHasZeroBoost(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        #expect(await s.boosts(forQuery: "saf", now: t0).isEmpty)
        #expect(await boost(s, query: "saf", resultID: "apps:safari", now: t0) == 0)
    }
}

@Test(arguments: StoreKind.allCases)
func recordedChoiceIsBoosted(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "saf", resultID: "apps:safari", at: t0)
        let b = await boost(s, query: "saf", resultID: "apps:safari", now: t0)
        #expect(b > 0 && b <= 1)
    }
}

@Test(arguments: StoreKind.allCases)
func boostAppliesToLongerAndShorterQueries(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "saf", resultID: "apps:safari", at: t0)
        let longer = await boost(s, query: "safa", resultID: "apps:safari", now: t0)
        let shorter = await boost(s, query: "sa", resultID: "apps:safari", now: t0)
        let unrelated = await boost(s, query: "xcode", resultID: "apps:safari", now: t0)
        #expect(longer > 0)
        #expect(shorter > 0)
        #expect(unrelated == 0)
    }
}

@Test(arguments: StoreKind.allCases)
func queryIsNormalized(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "Żół", resultID: "x:1", at: t0)
        let b = await boost(s, query: "zol", resultID: "x:1", now: t0)
        #expect(b > 0)
    }
}

@Test(arguments: StoreKind.allCases)
func moreChoicesBoostMore(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "s", resultID: "a:1", at: t0)
        for _ in 0..<5 { await s.record(query: "s", resultID: "a:2", at: t0) }
        let many = await boost(s, query: "s", resultID: "a:2", now: t0)
        let one = await boost(s, query: "s", resultID: "a:1", now: t0)
        #expect(many > one)
    }
}

@Test(arguments: StoreKind.allCases)
func recentChoiceBoostsMoreThanOld(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "s", resultID: "a:old", at: t0)
        await s.record(query: "s", resultID: "a:new", at: t0.addingTimeInterval(30 * day))
        let now = t0.addingTimeInterval(30 * day)
        let new = await boost(s, query: "s", resultID: "a:new", now: now)
        let old = await boost(s, query: "s", resultID: "a:old", now: now)
        #expect(new > old)
    }
}

@Test(arguments: StoreKind.allCases)
func boostStaysWithinUnitRange(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        for _ in 0..<10_000 { await s.record(query: "s", resultID: "a:1", at: t0) }
        let b = await boost(s, query: "s", resultID: "a:1", now: t0)
        #expect(b > 0 && b <= 1)
    }
}

@Test(arguments: StoreKind.allCases)
func oneLookupReturnsEveryRelatedResult(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "saf", resultID: "apps:safari", at: t0)
        await s.record(query: "sa", resultID: "apps:sandbox", at: t0)
        await s.record(query: "safari", resultID: "files:safari.txt", at: t0)
        await s.record(query: "xcode", resultID: "apps:xcode", at: t0)
        let boosts = await s.boosts(forQuery: "saf", now: t0)
        #expect(Set(boosts.keys) == ["apps:safari", "apps:sandbox", "files:safari.txt"])
        #expect(boosts.values.allSatisfy { $0 > 0 && $0 <= 1 })
    }
}

@Test(arguments: StoreKind.allCases)
func repeatedChoicesAreAggregatedNotLogged(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        for i in 0..<1_000 { await s.record(query: "Saf", resultID: "apps:safari", at: t0.addingTimeInterval(Double(i))) }
        await s.record(query: "saf", resultID: "apps:other", at: t0)
        #expect(await s.entryCount == 2)
    }
}

@Test(arguments: StoreKind.allCases)
func weightDecaysWithFourteenDayHalfLife(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "s", resultID: "a:1", at: t0)
        // One choice, one half-life later: weight 0.5 → 0.5 / 1.5.
        let decayed = await boost(s, query: "s", resultID: "a:1", now: t0.addingTimeInterval(14 * day))
        #expect(abs(decayed - 1.0 / 3.0) < 1e-9)
        // A second choice at that moment: weight 0.5 + 1 → 1.5 / 2.5.
        await s.record(query: "s", resultID: "a:1", at: t0.addingTimeInterval(14 * day))
        let again = await boost(s, query: "s", resultID: "a:1", now: t0.addingTimeInterval(14 * day))
        #expect(abs(again - 0.6) < 1e-9)
    }
}

@Test(arguments: StoreKind.allCases)
func relatedWeightsAreSummedPerResult(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "s", resultID: "a:1", at: t0)
        await s.record(query: "saf", resultID: "a:1", at: t0)
        let b = await boost(s, query: "sa", resultID: "a:1", now: t0)
        #expect(abs(b - 2.0 / 3.0) < 1e-9)
    }
}

@Test(arguments: StoreKind.allCases)
func emptyQueryIsIgnored(_ kind: StoreKind) async throws {
    try await kind.withStore { s in
        await s.record(query: "", resultID: "a:1", at: t0)
        await s.record(query: " \t", resultID: "a:1", at: t0)
        #expect(await s.entryCount == 0)
        await s.record(query: "saf", resultID: "a:1", at: t0)
        #expect(await s.boosts(forQuery: "", now: t0).isEmpty)
        #expect(await s.boosts(forQuery: "  ", now: t0).isEmpty)
    }
}


@Test func secondJSONStoreOnTheSameFileSeesTheRecords() async throws {
    let directory = try TemporaryDirectory()
    let url = directory.url.appendingPathComponent("usage.json")
    let first = JSONUsageStore(fileURL: url)
    await first.record(query: "saf", resultID: "apps:safari", at: t0)
    await first.record(query: "saf", resultID: "apps:safari", at: t0)
    let second = JSONUsageStore(fileURL: url)
    let expected = await boost(first, query: "saf", resultID: "apps:safari", now: t0)
    #expect(expected > 0)
    #expect(await boost(second, query: "saf", resultID: "apps:safari", now: t0) == expected)
    #expect(await second.entryCount == 1)
}

@Test func corruptJSONFileGivesNoBoosts() async throws {
    let directory = try TemporaryDirectory()
    let url = directory.url.appendingPathComponent("usage.json")
    try Data("not json {".utf8).write(to: url)
    let store = JSONUsageStore(fileURL: url)
    #expect(await store.boosts(forQuery: "saf", now: t0).isEmpty)
    #expect(await store.entryCount == 0)
    // The next record replaces the broken file with a valid one.
    await store.record(query: "saf", resultID: "apps:safari", at: t0)
    #expect(await boost(JSONUsageStore(fileURL: url), query: "saf", resultID: "apps:safari", now: t0) > 0)
}

@Test func decayedJSONEntriesAreDroppedWhenWriting() async throws {
    let directory = try TemporaryDirectory()
    let url = directory.url.appendingPathComponent("usage.json")
    let store = JSONUsageStore(fileURL: url)
    await store.record(query: "old", resultID: "a:1", at: t0)
    // 200 days are over 14 half-lives: the old weight is far below 0.01.
    await store.record(query: "new", resultID: "a:2", at: t0.addingTimeInterval(200 * day))
    #expect(await JSONUsageStore(fileURL: url).entryCount == 1)
}
