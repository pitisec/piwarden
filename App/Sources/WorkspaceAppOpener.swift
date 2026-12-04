import AppKit
import PaletteTools
import Synchronization

/// Opens applications and files and shows them in Finder through `NSWorkspace` (the palette's tools). From nextsol.
struct WorkspaceAppOpener: AppOpening, FileOpening {
    /// How long `open(appAt:)` waits for the system's answer. Refusals arrive at once; an application that takes
    /// longer than this to start counts as opened.
    private static let answerTime = Duration.milliseconds(500)

    func open(appAt path: String) async -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        return await Self.launch(URL(fileURLWithPath: path, isDirectory: true))
    }

    /// Opens the file in its default application, a folder in Finder. False when it is gone or the system refused.
    func open(fileAt path: String) async -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        return NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func revealInFinder(path: String) {
        // Without a directory hint: the URL of a file must not end in "/".
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    /// Launches or activates the application. False when the system refused within `answerTime`.
    /// Nonisolated, so the completion handler, called on a queue of the system's, is not taken for main-actor code.
    private nonisolated static func launch(_ url: URL) async -> Bool {
        await withCheckedContinuation { continuation in
            let answer = Answer(continuation)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                answer.give(error == nil)
            }
            Task {
                try? await Task.sleep(for: answerTime)
                answer.give(true)
            }
        }
    }
}

/// Resumes the continuation with the first answer given and ignores the rest.
private final class Answer: Sendable {
    private let continuation: Mutex<CheckedContinuation<Bool, Never>?>

    init(_ continuation: CheckedContinuation<Bool, Never>) {
        self.continuation = Mutex(continuation)
    }

    func give(_ opened: Bool) {
        continuation.withLock { $0.take() }?.resume(returning: opened)
    }
}
