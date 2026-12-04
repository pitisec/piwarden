import Foundation

/// Never reaches the network: every request fails at once. For the hermetic modes.
public struct OfflineRateFetcher: RateFetching {
    public struct Offline: Error {}

    public init() {}

    public func data(from url: URL) async throws -> Data { throw Offline() }
}

/// Keeps the exchange rates of a `RateStore` fresh in the background while it is enabled (the
/// currency tool enables it on the first use of Tools): reads `rates.json` once, refreshes at
/// once, then every `interval` (6 h), or `retryInterval` (15 min) after a refresh in which any
/// source failed (`.failed` or `.partial`). A refresh skipped because another one was running
/// is tried again after `skippedRetry`. Disabling cancels the loop; enabling again waits out what
/// is left of the interval since the last refresh, unless there are no rates at all, in which
/// case it refreshes at once. Never on the typing path.
///
/// The loop holds the refresher strongly, so it runs until `setEnabled(false)` cancels it;
/// disable the refresher before letting it go.
@MainActor
public final class RateRefresher {
    public let store: RateStore
    private let interval: Duration
    private let retryInterval: Duration
    private let skippedRetry: Duration
    private var task: Task<Void, Never>?
    private var loaded = false
    /// When the next refresh is due; nil = at once.
    private var nextDue: ContinuousClock.Instant?
    /// Told after reading the file and after each refresh that ran, so an open palette can
    /// search its text again with the new rates.
    public var onChange: () -> Void = {}
    /// Told the outcome of every refresh call the loop makes, skipped ones included (for tests).
    var onOutcome: (RefreshOutcome) -> Void = { _ in }

    public init(
        store: RateStore, interval: Duration = .seconds(6 * 3600), retryInterval: Duration = .seconds(15 * 60),
        skippedRetry: Duration = .seconds(1)
    ) {
        self.store = store
        self.interval = interval
        self.retryInterval = retryInterval
        self.skippedRetry = skippedRetry
    }

    public var isRunning: Bool { task != nil }

    /// Reads `rates.json` once (no network), e.g. so the settings can list the known codes
    /// while the source is off. Later calls do nothing.
    public func loadIfNeeded() async {
        guard !loaded else { return }
        loaded = true
        await store.load()
        onChange()
    }

    public func setEnabled(_ enabled: Bool) {
        guard enabled != isRunning else { return }
        guard enabled else {
            task?.cancel()
            task = nil
            return
        }
        // Without any rate there is nothing to wait for (e.g. the first fetch failed).
        if store.snapshot.rates.rates.isEmpty { nextDue = nil }
        // A strong capture: the loop ends by cancellation (see the type's documentation).
        task = Task { [self] in
            await loadIfNeeded()
            while !Task.isCancelled {
                if let due = nextDue {
                    do { try await Task.sleep(until: due, clock: .continuous) } catch { return }
                }
                let outcome = await store.refresh()
                onOutcome(outcome)
                // A refresh that got rates counts even when switched off meanwhile, so
                // switching back on waits for the interval; anything else from a loop that
                // was switched off is dropped, so it cannot delay the loop that replaced it.
                let gotRates = outcome == .updated || outcome == .partial
                guard gotRates || !Task.isCancelled else { return }
                switch outcome {
                case .updated: nextDue = .now + interval
                case .partial, .failed: nextDue = .now + retryInterval
                case .skipped: nextDue = .now + skippedRetry
                case .cancelled: return
                }
                if outcome != .skipped { onChange() }
            }
        }
    }
}
