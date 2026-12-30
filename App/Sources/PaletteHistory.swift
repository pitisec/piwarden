import Foundation

/// One query the palette was closed with: its chips (`#Work`, `>`…) and the text after them.
struct PaletteHistoryEntry: Codable, Equatable {
    var tokens: [String] = []
    var text: String

    /// What VoiceOver reads and what is compared: chips and text as typed.
    var spoken: String { (tokens + [text]).joined(separator: " ") }
    var isBlank: Bool { tokens.isEmpty && text.isEmpty }
}

/// The texts the palette was closed with, newest first, after nextsol's launcher: trimmed, never empty, no repeats, at
/// most `maxEntries`. `save` receives the whole list after every change.
@MainActor
final class PaletteQueryHistory {
    static let maxEntries = 50

    private(set) var entries: [PaletteHistoryEntry]
    private let save: ([PaletteHistoryEntry]) -> Void
    /// Set by `clear()`: the palette closes right after on the command that cleared it, which is not recorded.
    private var skipsNextRecord = false

    init(entries: [PaletteHistoryEntry] = [], save: @escaping ([PaletteHistoryEntry]) -> Void = { _ in }) {
        var cleaned: [PaletteHistoryEntry] = []
        for entry in entries {
            let entry = Self.cleaned(entry)
            guard !entry.isBlank, !cleaned.contains(entry) else { continue }
            cleaned.append(entry)
            if cleaned.count == Self.maxEntries { break }
        }
        self.entries = cleaned
        self.save = save
    }

    /// Puts `entry` (trimmed) first, removing an earlier copy; a blank one is ignored.
    func record(_ entry: PaletteHistoryEntry) {
        if skipsNextRecord {
            skipsNextRecord = false
            return
        }
        let entry = Self.cleaned(entry)
        guard !entry.isBlank, entries.first != entry else { return }
        entries.removeAll { $0 == entry }
        entries.insert(entry, at: 0)
        if entries.count > Self.maxEntries { entries.removeLast(entries.count - Self.maxEntries) }
        save(entries)
    }

    /// Empties it and saves the empty list. The next `record` is skipped: it is the palette closing on the command
    /// that cleared the history.
    func clear() {
        entries = []
        skipsNextRecord = true
        save(entries)
    }

    /// Empties it without skipping anything (the vault locked).
    func forget() {
        guard !entries.isEmpty else { return }
        entries = []
        save(entries)
    }

    private static func cleaned(_ entry: PaletteHistoryEntry) -> PaletteHistoryEntry {
        PaletteHistoryEntry(tokens: entry.tokens, text: entry.text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// ↑ / ↓ through a history in the palette's field, after nextsol: ↑ in an empty field brings the newest entry, ↑ again
/// older ones (the oldest stays), ↓ newer ones and past the newest an empty field. Typing leaves the history. A moment
/// after an entry shows, with more than one result, the arrows go back to the results; ⌥↑ / ⌥↓ (`always`) still go
/// through the history, whatever the field holds.
struct PaletteHistoryRecall: Equatable {
    /// How long an entry keeps the arrows before the results take them over.
    static let browsingWindow = Duration.milliseconds(700)

    private(set) var index: Int?
    /// True from a recall until the text changes, the palette closes, or the results take the arrows over.
    private(set) var isBrowsing = false

    /// `index` while the field still shows that entry.
    private func recalled(_ entries: [PaletteHistoryEntry], showing field: PaletteHistoryEntry) -> Int? {
        guard let index, entries.indices.contains(index), entries[index] == field else { return nil }
        return index
    }

    /// What ↑ puts in the field, or nil: then ↑ moves through the results.
    mutating func previous(_ entries: [PaletteHistoryEntry], showing field: PaletteHistoryEntry,
                           always: Bool = false) -> PaletteHistoryEntry? {
        guard !entries.isEmpty else { return nil }
        let current = recalled(entries, showing: field)
        if let current, isBrowsing || always {
            let older = min(current + 1, entries.count - 1)
            index = older
            isBrowsing = true
            return entries[older]
        }
        guard field.isBlank || always, current == nil || always else { return nil }
        index = 0
        isBrowsing = true
        return entries[0]
    }

    /// What ↓ puts in the field while it shows an entry (an empty field past the newest), or nil: then ↓ moves through
    /// the results.
    mutating func next(_ entries: [PaletteHistoryEntry], showing field: PaletteHistoryEntry,
                       always: Bool = false) -> PaletteHistoryEntry? {
        guard let current = recalled(entries, showing: field), isBrowsing || always else { return nil }
        if current == 0 {
            reset()
            return PaletteHistoryEntry(text: "")
        }
        index = current - 1
        isBrowsing = true
        return entries[current - 1]
    }

    /// The field changed: typing leaves the history, a recalled entry keeps it.
    mutating func fieldChanged(_ entries: [PaletteHistoryEntry], to field: PaletteHistoryEntry) {
        if recalled(entries, showing: field) == nil { reset() }
    }

    /// The arrows go back to the results; ⌥↑ / ⌥↓ still know the entry.
    mutating func endBrowsing() { isBrowsing = false }

    mutating func reset() {
        index = nil
        isBrowsing = false
    }
}

/// The Tools history on disk (the defaults, like the palette's recents). The vault's lives in memory only and goes
/// when the vault locks: what was searched there names logins.
enum PaletteHistoryStore {
    private static let toolsKey = "paletteToolsHistory"

    static func loadTools() -> [PaletteHistoryEntry] {
        (UserDefaults.standard.stringArray(forKey: toolsKey) ?? []).map { PaletteHistoryEntry(text: $0) }
    }

    static func saveTools(_ entries: [PaletteHistoryEntry]) {
        UserDefaults.standard.set(entries.map(\.text), forKey: toolsKey)
    }
}
