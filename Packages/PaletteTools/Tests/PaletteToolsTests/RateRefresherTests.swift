import Foundation
import Testing
@testable import PaletteTools

/// Waits for the condition, for a few seconds at most.
@MainActor
private func eventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(2))
    }
    return true
}

@MainActor
private func makeRefresher(_ fetcher: FakeRateFetcher, interval: Duration = .seconds(3600),
                           retry: Duration = .seconds(3600)) -> RateRefresher {
    RateRefresher(
        store: RateStore(fileURL: nil, fetcher: fetcher), interval: interval, retryInterval: retry,
        skippedRetry: .milliseconds(5))
}

@MainActor
struct RateRefresherTests {
    @Test func refreshesAtOnceThenWaitsForTheInterval() async {
        let fetcher = FakeRateFetcher(allSources())
        let refresher = makeRefresher(fetcher)
        var changes = 0
        refresher.onChange = { changes += 1 }
        refresher.setEnabled(true)
        #expect(await eventually { fetcher.requests.count == 3 && refresher.store.snapshot.status == .idle })
        #expect(await eventually { changes == 2 })   // the file read and the refresh
        try? await Task.sleep(for: .milliseconds(50))
        #expect(fetcher.requests.count == 3)
        refresher.setEnabled(false)
        #expect(!refresher.isRunning)
    }

    @Test func offAndOnAfterSuccessWaitsOutTheInterval() async {
        let fetcher = FakeRateFetcher(allSources())
        let refresher = makeRefresher(fetcher)
        var changes = 0
        refresher.onChange = { changes += 1 }
        refresher.setEnabled(true)
        // The second change comes once the loop has recorded the refresh.
        #expect(await eventually { changes == 2 })
        refresher.setEnabled(false)
        refresher.setEnabled(true)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(fetcher.requests.count == 3)
        refresher.setEnabled(false)
    }

    @Test func failedRefreshIsRetriedAfterTheShortInterval() async {
        let fetcher = FakeRateFetcher()
        let refresher = makeRefresher(fetcher, retry: .milliseconds(10))
        refresher.setEnabled(true)
        #expect(await eventually { fetcher.requests.count >= 6 })
        refresher.setEnabled(false)
    }

    @Test func failedFirstFetchThenOffAndOnFetchesPromptly() async {
        let fetcher = FakeRateFetcher()
        let refresher = makeRefresher(fetcher)   // the retry would take an hour
        var changes = 0
        refresher.onChange = { changes += 1 }
        refresher.setEnabled(true)
        // The second change comes once the loop has scheduled the hour-long retry.
        #expect(await eventually { changes == 2 && refresher.store.snapshot.status == .failed })
        refresher.setEnabled(false)
        for (url, data) in allSources() { fetcher.set(url, data) }
        refresher.setEnabled(true)
        #expect(await eventually { fetcher.requests.count == 6 && !refresher.store.snapshot.rates.rates.isEmpty })
        refresher.setEnabled(false)
    }

    @Test func offAndOnDuringAFetchFetchesAgain() async {
        let fetcher = FakeRateFetcher(allSources(), hold: true)
        let refresher = makeRefresher(fetcher)
        refresher.setEnabled(true)
        #expect(await eventually { fetcher.requests.count == 3 })
        refresher.setEnabled(false)
        refresher.setEnabled(true)
        // The cancelled refresh ends with nothing; the new loop must not take the skipped
        // call for a success and wait six hours.
        #expect(await eventually { fetcher.requests.count == 6 })
        fetcher.release()
        #expect(await eventually {
            !refresher.store.snapshot.rates.rates.isEmpty && refresher.store.snapshot.status == .idle
        })
        refresher.setEnabled(false)
    }

    @Test func partialFailureIsRetriedAfterTheShortInterval() async {
        var sources = allSources()
        sources[RateStore.nbpTableBURL] = nil
        let fetcher = FakeRateFetcher(sources)
        let refresher = makeRefresher(fetcher, retry: .milliseconds(10))   // the interval is an hour
        refresher.setEnabled(true)
        #expect(await eventually { fetcher.requests.count >= 6 })
        #expect(refresher.store.snapshot.rates.rates["USD"] != nil)
        refresher.setEnabled(false)
    }

    @Test func skippedRefreshIsRetried() async {
        // Every source fails, and a held request outlives its cancelled loop, so the new loop's
        // first refresh is sure to find the old one still running.
        let fetcher = FakeRateFetcher(hold: true, holdIgnoresCancellation: true)
        let refresher = makeRefresher(fetcher)   // a failure would be retried only after an hour
        var outcomes: [RefreshOutcome] = []
        refresher.onOutcome = { outcomes.append($0) }
        refresher.setEnabled(true)
        #expect(await eventually { fetcher.requests.count == 3 })
        refresher.setEnabled(false)
        refresher.setEnabled(true)
        #expect(await eventually { outcomes.contains(.skipped) })
        #expect(fetcher.requests.count == 3)
        fetcher.release()
        // Only the skipped-retry can fetch again: the old loop's failure is dropped.
        #expect(await eventually { fetcher.requests.count == 6 })
        #expect(await eventually { outcomes.last == .failed })
        refresher.setEnabled(false)
    }

    @Test func loadIfNeededReadsOnceWithoutFetching() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "PaletteToolsTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "rates.json", directoryHint: .notDirectory)
        await RateStore(fileURL: url, fetcher: FakeRateFetcher(allSources())).refresh()
        let fetcher = FakeRateFetcher()
        let refresher = RateRefresher(store: RateStore(fileURL: url, fetcher: fetcher))
        await refresher.loadIfNeeded()
        #expect(refresher.store.snapshot.rates.rates["USD"] != nil)
        #expect(fetcher.requests.isEmpty)
        #expect(!refresher.isRunning)
    }

    @Test func refreshOutcomes() async {
        let fetcher = FakeRateFetcher(allSources(), hold: true)
        let store = RateStore(fileURL: nil, fetcher: fetcher)
        let first = Task { await store.refresh() }
        #expect(await eventually { fetcher.requests.count >= 3 })
        #expect(await store.refresh() == .skipped)
        fetcher.release()
        #expect(await first.value == .updated)
        #expect(await RateStore(fileURL: nil, fetcher: FakeRateFetcher()).refresh() == .failed)
        var partialSources = allSources()
        partialSources[RateStore.nbpTableBURL] = nil
        #expect(await RateStore(fileURL: nil, fetcher: FakeRateFetcher(partialSources)).refresh() == .partial)
        fetcher.hold()
        let cancelled = Task { await store.refresh() }
        #expect(await eventually { fetcher.requests.count >= 6 })
        cancelled.cancel()
        #expect(await cancelled.value == .cancelled)
    }
}
