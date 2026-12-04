import Foundation
import Synchronization

/// Converts what is on the clipboard (Base64 of text, then JSON, then any other text), under `clip `: the options for
/// the content, chosen by a word (`clip snake`, `clip upper`, `clip base64`), and Return writes the result back.
/// Passwords and other content marked as not for clipboard tools, and text over 1 MB, are never read.
/// From nextsol's `ConverterProvider`, without its clipboard history and its row outside the prefix.
public struct ConverterTool: PaletteTool {
    public let id = "converter"
    public let prefixes = ["clip"]
    public let symbol = "arrow.triangle.2.circlepath"
    public var name: String { String(localized: "Clipboard Converter", bundle: .module) }
    public var summary: String { String(localized: "JSON, letter case and Base64 of the text on the clipboard", bundle: .module) }

    static let maxTextBytes = 1_048_576

    private let access: any ClipboardTextAccess
    private let formats: [any ClipboardFormat]
    private let cache = RecognitionCache()

    public init(access: any ClipboardTextAccess, formats: [any ClipboardFormat] = [Base64Format(), JSONFormat(), TextFormat()]) {
        self.access = access
        self.formats = formats
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let clipboard = String(localized: "Clipboard", bundle: .module)
        let (found, changeCount) = await recognized()
        guard let found else { return ToolSection(title: clipboard, rows: [Self.infoRow]) }
        let rows = optionRows(for: query.text, found, shownChangeCount: changeCount)
        return ToolSection(title: clipboard + " · " + found.content.summary, rows: rows.isEmpty ? [Self.infoRow] : rows)
    }

    private static var infoRow: ToolResult {
        ToolResult(id: "info", title: String(localized: "Nothing to convert on the clipboard", bundle: .module),
                   symbol: "doc.on.clipboard", perform: nil)
    }

    // MARK: - Recognition

    private struct Recognition: Sendable {
        let format: any ClipboardFormat
        let content: RecognizedContent
    }

    /// The last recognition, valid while the pasteboard's change count stays the same, so typing does not read or
    /// parse the clipboard again. Stored as its task the moment the clipboard is read: queries that arrive while it is
    /// still parsing wait for the same one.
    private final class RecognitionCache: Sendable {
        struct Entry: Sendable {
            let changeCount: Int
            let recognition: Task<Recognition?, Never>
        }

        let entry = Mutex<Entry?>(nil)
    }

    /// Reads the pasteboard on the main actor only when it changed; parses off the main actor.
    /// Also returns the pasteboard's change count the recognition is for.
    private func recognized() async -> (Recognition?, Int) {
        let access = access
        let cache = cache
        let formats = formats
        let (task, changeCount) = await MainActor.run { () -> (Task<Recognition?, Never>, Int) in
            let changeCount = access.changeCount
            if let entry = cache.entry.withLock({ $0 }), entry.changeCount == changeCount {
                return (entry.recognition, changeCount)
            }
            let current = access.currentText(maxBytes: Self.maxTextBytes)
            let text = current?.isSensitive == false ? current?.text : nil
            let task = Task.detached(priority: .userInitiated) { text.flatMap { Self.recognize($0, formats: formats) } }
            cache.entry.withLock { $0 = RecognitionCache.Entry(changeCount: changeCount, recognition: task) }
            return (task, changeCount)
        }
        return (await task.value, changeCount)
    }

    private static func recognize(_ text: String, formats: [any ClipboardFormat]) -> Recognition? {
        for format in formats {
            if let content = format.recognize(text) { return Recognition(format: format, content: content) }
        }
        return nil
    }

    // MARK: - Options

    /// The bare prefix lists the default options, then the ones nextsol listed below its history (encoding).
    private func optionRows(for text: String, _ found: Recognition, shownChangeCount: Int) -> [ToolResult] {
        let format = found.format
        let access = access
        var shown = found.content.shown(for: text)
        if ConverterOperation.selected(by: text) == nil {
            shown = shown.filter(\.isShownByDefault) + shown.filter { !$0.isShownByDefault }
        }
        return shown.map { option in
            let operation = option.operation
            return ToolResult(id: operation.rawValue, title: operation.title(format: found.content.formatName),
                              subtitle: option.preview, symbol: symbol) {
                await Self.replace(using: format, operation, access: access, shownChangeCount: shownChangeCount)
                    ? .dismiss(flash: String(localized: "Replaced on the clipboard", bundle: .module))
                    : .dismiss(flash: nil)
            }
        }
    }

    /// Converts the clipboard and writes the result back, only while it still holds the content the rows previewed
    /// (`shownChangeCount`): writes nothing (false) when the clipboard changed since — including by an earlier Return,
    /// so a second one never converts the result again — or during the conversion, or the result is the text already
    /// there.
    @MainActor
    private static func replace(using format: any ClipboardFormat, _ operation: ConverterOperation, access: any ClipboardTextAccess,
                                shownChangeCount: Int) async -> Bool {
        let changeCount = access.changeCount
        guard changeCount == shownChangeCount else { return false }
        guard let current = access.currentText(maxBytes: maxTextBytes), !current.isSensitive else { return false }
        guard let output = await convert(current.text, format: format, operation: operation),
              access.changeCount == changeCount, output != current.text else { return false }
        access.write(output)
        return true
    }

    /// Nonisolated, so the conversion runs off the main actor.
    private static func convert(_ text: String, format: any ClipboardFormat, operation: ConverterOperation) async -> String? {
        format.apply(operation, to: text)
    }
}
