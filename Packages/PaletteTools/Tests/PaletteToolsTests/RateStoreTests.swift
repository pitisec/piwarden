import Foundation
import Synchronization
import Testing
@testable import PaletteTools

private struct FetchFailed: Error {}

/// Answers each URL with the data set for it; anything else fails. Can hold every request until
/// `release()` so a test can look at the store while it fetches; with `holdIgnoresCancellation`
/// a held request keeps waiting even when its task is cancelled.
final class FakeRateFetcher: RateFetching {
    private let responses: Mutex<[URL: Data]>
    private let held = Mutex(false)
    private let requested = Mutex<[URL]>([])
    private let holdIgnoresCancellation: Bool

    init(_ responses: [URL: Data] = [:], hold: Bool = false, holdIgnoresCancellation: Bool = false) {
        self.responses = Mutex(responses)
        self.holdIgnoresCancellation = holdIgnoresCancellation
        held.withLock { $0 = hold }
    }

    var requests: [URL] { requested.withLock { $0 } }

    func set(_ url: URL, _ data: Data?) { responses.withLock { $0[url] = data } }
    func hold() { held.withLock { $0 = true } }
    func release() { held.withLock { $0 = false } }

    func data(from url: URL) async throws -> Data {
        requested.withLock { $0.append(url) }
        if holdIgnoresCancellation {
            // A detached task does not inherit the caller's cancellation.
            await Task.detached { [self] in
                while held.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(2)) }
            }.value
        }
        while held.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) }
        guard let data = responses.withLock({ $0[url] }) else { throw FetchFailed() }
        return data
    }
}

func allSources() -> [URL: Data] {
    [
        RateStore.nbpTableAURL: Data(nbpTableASample.utf8),
        RateStore.nbpTableBURL: Data(nbpTableBSample.utf8),
        RateStore.openERURL: Data(openERSample.utf8),
    ]
}

private func withTempDir(_ body: (URL) async throws -> Void) async rethrows {
    let dir = FileManager.default.temporaryDirectory
        .appending(path: "PaletteToolsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: dir) }
    try await body(dir.appending(path: "rates.json", directoryHint: .notDirectory))
}

private func makeStore(_ fetcher: FakeRateFetcher, fileURL: URL? = nil) -> RateStore {
    RateStore(fileURL: fileURL, fetcher: fetcher)
}

struct RateStoreTests {
    @Test func startsEmptyAndIdle() {
        let snapshot = makeStore(FakeRateFetcher()).snapshot
        #expect(snapshot.rates.rates.isEmpty)
        #expect(snapshot.status == .idle)
    }

    @Test func urlsAreTheBindingOnes() {
        #expect(RateStore.nbpTableAURL.absoluteString == "https://api.nbp.pl/api/exchangerates/tables/A/?format=json")
        #expect(RateStore.nbpTableBURL.absoluteString == "https://api.nbp.pl/api/exchangerates/tables/B/?format=json")
        #expect(RateStore.openERURL.absoluteString == "https://open.er-api.com/v6/latest/PLN")
    }

    @Test func refreshMergesAllSourcesWithPriority() async {
        let fetcher = FakeRateFetcher(allSources())
        // open.er-api also has USD; NBP A must win.
        let store = makeStore(fetcher)
        await store.refresh()
        let snapshot = store.snapshot
        #expect(snapshot.status == .idle)
        #expect(snapshot.rates.rates["USD"]?.source == .nbpA)
        #expect(snapshot.rates.rates["USD"]?.plnPerUnit == 4.0819)
        #expect(snapshot.rates.rates["AFN"]?.source == .nbpB)
        #expect(snapshot.rates.rates["BTN"]?.source == .openER)
        #expect(Set(fetcher.requests) == [RateStore.nbpTableAURL, RateStore.nbpTableBURL, RateStore.openERURL])
    }

    @Test func failingSourceKeepsTheOthersAndItsPreviousRates() async {
        let fetcher = FakeRateFetcher(allSources())
        let store = makeStore(fetcher)
        await store.refresh()
        fetcher.set(RateStore.nbpTableBURL, nil)
        fetcher.set(RateStore.nbpTableAURL, Data(nbpTableASample.replacingOccurrences(of: "4.0819", with: "4.1").utf8))
        #expect(await store.refresh() == .partial)
        let snapshot = store.snapshot
        #expect(snapshot.status == .idle)
        #expect(snapshot.rates.rates["USD"]?.plnPerUnit == 4.1)
        #expect(snapshot.rates.rates["AFN"]?.source == .nbpB)
        #expect(snapshot.rates.rates["BTN"]?.source == .openER)
    }

    @Test func codeDroppedByNBPFallsBackToOpenER() async {
        let fetcher = FakeRateFetcher(allSources())
        let store = makeStore(fetcher)
        await store.refresh()
        #expect(store.snapshot.rates.rates["JPY"]?.source == .nbpA)
        // Table A stops quoting JPY; open.er-api has it.
        fetcher.set(RateStore.nbpTableAURL, Data(nbpTableASample.replacingOccurrences(
            of: #",\#n{"currency":"jen (Japonia)","code":"JPY","mid":0.026431}"#, with: "").utf8))
        fetcher.set(RateStore.openERURL, Data(openERSample.replacingOccurrences(of: #""BTN":20"#, with: #""BTN":20,"JPY":40"#).utf8))
        #expect(await store.refresh() == .updated)
        let jpy = store.snapshot.rates.rates["JPY"]
        #expect(jpy?.source == .openER)
        #expect(jpy?.plnPerUnit == 1.0 / 40)
        #expect(store.snapshot.rates.rates["USD"]?.source == .nbpA)
    }

    @Test func codeMovedFromTableAToTableBComesFromTableB() async {
        let fetcher = FakeRateFetcher(allSources())
        let store = makeStore(fetcher)
        await store.refresh()
        fetcher.set(RateStore.nbpTableAURL, Data(nbpTableASample.replacingOccurrences(
            of: #",\#n{"currency":"jen (Japonia)","code":"JPY","mid":0.026431}"#, with: "").utf8))
        fetcher.set(RateStore.nbpTableBURL, Data(nbpTableBSample.replacingOccurrences(
            of: #""mid":0.010612}"#, with: #""mid":0.010612},{"currency":"jen","code":"JPY","mid":0.027}"#).utf8))
        await store.refresh()
        #expect(store.snapshot.rates.rates["JPY"]?.source == .nbpB)
        #expect(store.snapshot.rates.rates["JPY"]?.plnPerUnit == 0.027)
    }

    @Test func malformedResponseCountsAsFailure() async {
        let fetcher = FakeRateFetcher([
            RateStore.nbpTableAURL: Data("garbage".utf8),
            RateStore.nbpTableBURL: Data(nbpTableBSample.utf8),
        ])
        let store = makeStore(fetcher)
        await store.refresh()
        #expect(store.snapshot.status == .idle)
        #expect(Set(store.snapshot.rates.rates.keys) == ["AFN", "AMD"])
    }

    @Test func allFailingSetsFailedAndKeepsRates() async {
        let fetcher = FakeRateFetcher(allSources())
        let store = makeStore(fetcher)
        await store.refresh()
        let before = store.snapshot.rates
        for url in allSources().keys { fetcher.set(url, nil) }
        await store.refresh()
        #expect(store.snapshot.status == .failed)
        #expect(store.snapshot.rates == before)
        // A later success clears the failure.
        fetcher.set(RateStore.openERURL, Data(openERSample.utf8))
        await store.refresh()
        #expect(store.snapshot.status == .idle)
    }

    @Test func statusIsFetchingWhileRefreshing() async {
        let fetcher = FakeRateFetcher(allSources(), hold: true)
        let store = makeStore(fetcher)
        let refresh = Task { await store.refresh() }
        while fetcher.requests.count < 3 { try? await Task.sleep(for: .milliseconds(2)) }
        // Read synchronously, without awaiting the actor that is busy fetching.
        let during = store.snapshot
        #expect(during.status == .fetching)
        #expect(during.rates.rates.isEmpty)
        fetcher.release()
        _ = await refresh.value
        #expect(store.snapshot.status == .idle)
    }

    @Test func savesAndLoadsInAFreshStore() async {
        await withTempDir { url in
            let store = makeStore(FakeRateFetcher(allSources()), fileURL: url)
            await store.refresh()
            #expect(FileManager.default.fileExists(atPath: url.path))
            let fresh = makeStore(FakeRateFetcher(), fileURL: url)
            #expect(fresh.snapshot.rates.rates.isEmpty)
            await fresh.load()
            #expect(fresh.snapshot.rates == store.snapshot.rates)
            #expect(fresh.snapshot.status == .idle)
        }
    }

    @Test func allFailingDoesNotWriteAFile() async {
        await withTempDir { url in
            let store = makeStore(FakeRateFetcher(), fileURL: url)
            await store.refresh()
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func loadWithoutFileOrWithGarbageKeepsRates() async throws {
        try await withTempDir { url in
            let store = makeStore(FakeRateFetcher(), fileURL: url)
            await store.load()
            #expect(store.snapshot.rates.rates.isEmpty)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("nope".utf8).write(to: url)
            await store.load()
            #expect(store.snapshot.rates.rates.isEmpty)
        }
        await makeStore(FakeRateFetcher()).load()   // no file URL: nothing to do
    }

    @Test func loadSanitizesTheFileLikeTheParsers() async throws {
        try await withTempDir { url in
            func rate(_ value: Double) -> String {
                #"{"plnPerUnit":\#(value),"source":"nbpA","date":"2026-11-24T00:00:00Z"}"#
            }
            let json = #"{"rates":{"usd":\#(rate(4.08)),"PLN":\#(rate(1)),"EUR":\#(rate(-1)),"GBP":\#(rate(0)),"CHF":\#(rate(4.6))}}"#
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(json.utf8).write(to: url)
            let store = makeStore(FakeRateFetcher(), fileURL: url)
            await store.load()
            let rates = store.snapshot.rates.rates
            #expect(Set(rates.keys) == ["USD", "CHF"])
            #expect(rates["USD"]?.plnPerUnit == 4.08)
            #expect(store.snapshot.rates.rate("usd")?.plnPerUnit == 4.08)
        }
    }

    @Test func cancelledRefreshStaysIdleAndKeepsRates() async {
        let fetcher = FakeRateFetcher(allSources())
        let store = makeStore(fetcher)
        await store.refresh()
        let before = store.snapshot.rates
        fetcher.hold()
        let task = Task { await store.refresh() }
        while fetcher.requests.count < 6 { try? await Task.sleep(for: .milliseconds(2)) }
        task.cancel()
        _ = await task.value
        #expect(store.snapshot.status == .idle)
        #expect(store.snapshot.rates == before)
    }

    @Test func concurrentRefreshesShareOneFetch() async {
        let fetcher = FakeRateFetcher(allSources(), hold: true)
        let store = makeStore(fetcher)
        let first = Task { await store.refresh() }
        while fetcher.requests.count < 3 { try? await Task.sleep(for: .milliseconds(2)) }
        let second = Task { await store.refresh() }
        _ = await second.value
        fetcher.release()
        _ = await first.value
        #expect(fetcher.requests.count == 3)
        #expect(store.snapshot.status == .idle)
    }
}
