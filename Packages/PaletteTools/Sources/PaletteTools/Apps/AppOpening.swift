/// Launches applications and shows them in Finder. The app target implements it with
/// `NSWorkspace`; the package stays free of AppKit.
public protocol AppOpening: Sendable {
    /// false when the application could not be launched (for example, it is gone).
    @MainActor func open(appAt path: String) async -> Bool
    @MainActor func revealInFinder(path: String)
}
