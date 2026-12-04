/// Plain-text access to the system pasteboard for the converter; the app implements it with
/// `NSPasteboard`. Tests and hermetic modes use fakes, never the real pasteboard.
public protocol ClipboardTextAccess: Sendable {
    /// Changes whenever the pasteboard content changes; cheap to read.
    @MainActor var changeCount: Int { get }
    /// The pasteboard's plain text; nil when there is none or it is longer than `maxBytes`
    /// (UTF-8) or is not valid UTF-8. `isSensitive`: the copying application marked it as not
    /// for clipboard tools: a password (concealed), transient or auto-generated content.
    @MainActor func currentText(maxBytes: Int) -> (text: String, isSensitive: Bool)?
    /// Replaces the pasteboard content with `text`.
    @MainActor func write(_ text: String)
}
