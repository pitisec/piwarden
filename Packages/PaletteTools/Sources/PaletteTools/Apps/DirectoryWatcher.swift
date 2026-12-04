import CoreServices
import Foundation
import Synchronization

/// Watches directories recursively with FSEvents and reports that something changed below them.
///
/// Events are coalesced: the first event opens a window of `latency`, and `onChange` runs once
/// when the window closes, however many events arrived meanwhile. An event after the window
/// opens the next one, so a change is never lost and calls are at least `latency` apart.
public final class DirectoryWatcher: Sendable {
    private let core: Core

    /// `onChange` is called on an arbitrary thread, at most once per `latency`
    /// regardless of the number of events.
    public init(
        paths: [String], latency: Duration = .seconds(2),
        onChange: @escaping @Sendable () -> Void
    ) {
        core = Core(paths: paths, latency: latency, onChange: onChange)
    }

    deinit { core.stop() }

    /// Starts watching the paths that exist. Does nothing when already started,
    /// or when no path exists.
    public func start() { core.start() }

    /// Stops watching. Once it returns, `onChange` is not called again (until the next `start()`)
    /// and the stream is gone, also when several threads call it at once.
    /// Safe to call from inside `onChange`; that call alone does not wait for the teardown
    /// another thread has started, which then follows as soon as `onChange` returns.
    public func stop() { core.stop() }
}

/// The part the FSEvents stream keeps alive. The stream retains it through the context's
/// retain/release callbacks, so an event that is delivered while the `DirectoryWatcher` is
/// going away still finds a live object. The resulting cycle (core -> stream -> core) is
/// broken by `stop()`, which `DirectoryWatcher.deinit` always calls.
private final class Core: Sendable {
    private struct State {
        var stream: FSEventStreamRef?
        /// True while a window is open, that is, an `onChange` call is scheduled.
        var windowOpen = false
        /// Bumped by `stop()`, so a window opened before it never fires.
        var generation = 0
    }

    /// How long FSEvents itself batches events before handing them over.
    private static let streamLatency: CFTimeInterval = 0.05

    private let paths: [String]
    private let latency: Duration
    private let onChange: @Sendable () -> Void
    /// Serial: stream callbacks, `onChange` calls and the teardown in `stop()` all run here.
    private let queue = DispatchQueue(label: "PaletteTools.directory-watcher")
    private let queueKey = DispatchSpecificKey<Bool>()
    private let state = Mutex(State())

    init(paths: [String], latency: Duration, onChange: @escaping @Sendable () -> Void) {
        self.paths = paths
        self.latency = latency
        self.onChange = onChange
        queue.setSpecific(key: queueKey, value: true)
    }

    func start() {
        state.withLock { state in
            guard state.stream == nil else { return }
            let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
            guard !existing.isEmpty else { return }

            var context = FSEventStreamContext(
                version: 0,
                info: Unmanaged.passUnretained(self).toOpaque(),
                retain: { info in
                    guard let info else { return nil }
                    _ = Unmanaged<Core>.fromOpaque(info).retain()
                    return info
                },
                release: { info in
                    guard let info else { return }
                    Unmanaged<Core>.fromOpaque(info).release()
                },
                copyDescription: nil)
            let callback: FSEventStreamCallback = { stream, info, _, _, _, _ in
                guard let info else { return }
                Unmanaged<Core>.fromOpaque(info).takeUnretainedValue().eventsArrived(from: stream)
            }
            guard let stream = FSEventStreamCreate(
                kCFAllocatorDefault, callback, &context, existing as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), Self.streamLatency,
                FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
            else { return }
            FSEventStreamSetDispatchQueue(stream, queue)
            guard FSEventStreamStart(stream) else {
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
                return
            }
            state.stream = stream
        }
    }

    func stop() {
        let onQueue = DispatchQueue.getSpecific(key: queueKey) == true
        let stream = state.withLock { state -> FSEventStreamRef? in
            guard let stream = state.stream else { return nil }
            state.stream = nil
            state.windowOpen = false
            state.generation += 1
            if !onQueue {
                // Queued while the lock is held: a concurrent `stop()` that finds the stream
                // already taken is then sure to line up behind this teardown.
                // The address, not the pointer: a non-Sendable value must not cross queues.
                let address = UInt(bitPattern: stream)
                queue.async {
                    if let stream = FSEventStreamRef(bitPattern: address) { Self.tearDown(stream) }
                }
            }
            return stream
        }
        if onQueue {
            // Called from `onChange` or from a release on the queue: already serialized, and
            // waiting for the queue here would deadlock. When another thread took the stream,
            // its teardown runs as soon as the current block returns.
            if let stream { Self.tearDown(stream) }
        } else {
            // Waits for a running `onChange` to return and for the teardown, whichever call
            // queued it; whatever is still queued behind finds the stream gone or the
            // generation changed and does nothing.
            queue.sync {}
        }
    }

    private static func tearDown(_ stream: FSEventStreamRef) {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    /// Runs on `queue`.
    private func eventsArrived(from stream: ConstFSEventStreamRef) {
        // The address, not the pointer: a non-Sendable value must not cross into the lock.
        let source = UInt(bitPattern: stream)
        let generation = state.withLock { state -> Int? in
            // A callback queued before `stop()` may still arrive; it belongs to a dead stream.
            guard let current = state.stream, UInt(bitPattern: current) == source,
                  !state.windowOpen
            else { return nil }
            state.windowOpen = true
            return state.generation
        }
        guard let generation else { return }
        queue.asyncAfter(deadline: .now() + latency.timeInterval) { [self] in
            windowClosed(generation: generation)
        }
    }

    /// Runs on `queue`.
    private func windowClosed(generation: Int) {
        let stillCurrent = state.withLock { state in
            guard state.generation == generation, state.windowOpen else { return false }
            state.windowOpen = false
            return true
        }
        if stillCurrent { onChange() }
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / 1e18
    }
}
