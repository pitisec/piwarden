import AppKit
import SSHAgent
import SwiftUI
import PaletteTools

/// Control+Return in the palette's field opens the system text menu, and Option+Return puts a line break in it (the
/// cursor drops to an invisible second line). Catch both first and run the shortcut.
private final class ControlReturnMonitor: @unchecked Sendable {
    var onFire: (EventModifiers) -> Void = { _ in }
    private var token: Any?

    func start() {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.window is QuickSearchPanel else { return event }
            guard event.keyCode == 36 || event.keyCode == 76 else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags.contains(.control) || flags.contains(.option) else { return event }
            if event.isARepeat { return nil }
            var modifiers: EventModifiers = flags.contains(.control) ? [.control] : []
            if flags.contains(.shift) { modifiers.insert(.shift) }
            if flags.contains(.option) { modifiers.insert(.option) }
            if flags.contains(.command) { modifiers.insert(.command) }
            MainActor.assumeIsolated { self?.onFire(modifiers) }
            return nil
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }
}

/// The palette's copy keys: ⌃⌘C username, ⌥⌘C password, ⌘C code, ⌃⌘N notes. The first two are also the vault window's
/// Item menu keys, and AppKit matches those before the palette's field sees the key — so over another app nothing was
/// copied, and inside the vault window the menu copied the window's selected item instead of the highlighted result.
/// Catch them for the palette's own panel. A plain ⌘C copies the code only when the field has no selected text: with a
/// selection it is the field's own Copy, as everywhere.
private final class PaletteCopyMonitor: @unchecked Sendable {
    /// What the keys copy; the palette decides from its highlighted row.
    enum Target { case username, password, code, notes }
    var onFire: (Target) -> Void = { _ in }
    private var token: Any?

    func start() {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.window is QuickSearchPanel else { return event }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard flags.contains(.command) else { return event }
            // Layout-independent: the character the key makes without modifiers, and the modifiers beside ⌘.
            let target: Target
            switch (event.charactersIgnoringModifiers?.lowercased(),
                    flags.contains(.shift), flags.contains(.option), flags.contains(.control)) {
            case ("c", false, false, true): target = .username
            case ("c", false, true, false): target = .password
            case ("c", false, false, false):
                if let editor = event.window?.firstResponder as? NSTextView, editor.selectedRange().length > 0 { return event }
                target = .code
            case ("n", false, false, true): target = .notes
            default: return event
            }
            if event.isARepeat { return nil }
            MainActor.assumeIsolated { self?.onFire(target) }
            return nil
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }
}

/// The modifier keys held over the palette, so the footer can point at the one shortcut they lead to.
private final class PaletteModifierMonitor: @unchecked Sendable {
    var onChange: (NSEvent.ModifierFlags) -> Void = { _ in }
    private var token: Any?

    func start() {
        guard token == nil else { return }
        token = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard event.window is QuickSearchPanel else { return event }
            let flags = event.modifierFlags.intersection([.shift, .control, .option, .command])
            MainActor.assumeIsolated { self?.onChange(flags) }
            return event
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }
}

/// One key hint in the palette's footer.
private struct PaletteHint {
    let keys: String
    let label: LocalizedStringKey
    var enabled = true
    /// Types into another app: ⇧ held as well also presses Return, so the hint stays lit and says so.
    var submits = false
    /// ⌘ held as well: the same field copied instead (⌃⌘C, ⌥⌘C), shown in this hint's place.
    var copy: (keys: String, label: LocalizedStringKey)? = nil

    /// The keys with ⇧ in front, the key added to what is already held.
    var withShift: String { keys.contains("⇧") ? keys : "⇧" + keys }

    /// The modifiers the hint's keys ask for (⌃ ⌥ ⇧ ⌘), the rest being the key itself.
    var modifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if keys.contains("⌃") { flags.insert(.control) }
        if keys.contains("⌥") { flags.insert(.option) }
        if keys.contains("⇧") { flags.insert(.shift) }
        if keys.contains("⌘") { flags.insert(.command) }
        return flags
    }
}

/// Sample the desktop behind the floating panel. Light mode uses a lighter material plus a white wash,
/// so the card stays light when it floats over another app.
private struct PaletteBackdrop: NSViewRepresentable {
    var dark: Bool

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = DragVisualEffectView()
        view.blendingMode = .behindWindow
        view.state = .active
        view.material = dark ? .hudWindow : .popover
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = dark ? .hudWindow : .popover
    }
}

/// Empty parts of the palette (the blur, the padding) drag the panel. Controls stay clickable.
private final class DragVisualEffectView: NSVisualEffectView {
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let start = NSEvent.mouseLocation
        let origin = window.frame.origin
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { next, stop in
            guard let next else { return }
            if next.type == .leftMouseUp {
                stop.pointee = true
                return
            }
            let now = NSEvent.mouseLocation
            window.setFrameOrigin(NSPoint(x: origin.x + now.x - start.x, y: origin.y + now.y - start.y))
        }
    }
}

/// Moves the command palette with the pointer. A few points of movement so a click still selects a row,
/// and the search field is left out so selecting text there doesn't drag the panel.
/// Uses `NSEvent.mouseLocation` (screen coordinates) rather than SwiftUI's `value.translation`, which is
/// window-local and would oscillate as the panel itself moves under the pointer.
private struct PanelDrag: ViewModifier {
    @State private var dragStart: (mouse: NSPoint, origin: NSPoint)?

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 4)
                .onChanged { _ in
                    guard let panel = NSApp.windows.first(where: { $0 is QuickSearchPanel && $0.isVisible }) else { return }
                    let now = NSEvent.mouseLocation
                    if dragStart == nil { dragStart = (now, panel.frame.origin) }
                    guard let start = dragStart else { return }
                    panel.setFrameOrigin(NSPoint(x: start.origin.x + now.x - start.mouse.x,
                                                 y: start.origin.y + now.y - start.mouse.y))
                }
                .onEnded { _ in dragStart = nil }
        )
    }
}

/// One runnable action in the palette.
struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var shortcut: String?
    var keywords: [String] = []
    /// Runs with the palette still open (it changes the palette itself, like opening a tool).
    var keepsOpen = false
    /// Where it leads, beside the title ("Settings › Accounts"): for commands named after something elsewhere.
    var detail: String?
    let run: @MainActor () -> Void

    func matches(_ q: String) -> Bool {
        title.localizedCaseInsensitiveContains(q) || keywords.contains { $0.localizedCaseInsensitiveContains(q) }
    }
}

/// The command palette (the global shortcut from Settings, ⇧⌘Space by default, in any app), after the Liquid search design:
/// a big field, ranked items (the highlighted one opened up with its live code and keys), and commands to run.
/// Scopes narrow it (`>` commands, `#folder`, `@account`, `card:`…); → or Tab opens an item's every action; `gen 24`
/// makes a password; a locked vault unlocks right here.
struct CommandPalette: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    let close: () -> Void
    var sizeChanged: (CGSize) -> Void = { _ in }
    /// Snapshots: start with this typed, and (optionally) the first item's actions open.
    var initialQuery = ""
    var initialActions = false
    @Environment(\.reduceTransparency) private var reduceTransparency
    @State private var query = ""
    /// Scopes already turned into chips (`>`, `#Work`, `card:`…), ahead of the typed text.
    @State private var scopeTokens: [String] = []
    @State private var index = 0
    /// Hover picks a row only after the mouse moved, not when rows slide under a resting pointer (see PointerGate).
    @State private var pointer = PointerGate()
    /// The item ↑ / ↓ chose, so it stays chosen when the window's title adds rows above it.
    @State private var chosenItemID: String?
    /// ↑ / ↓ through what the palette was closed with (see PaletteHistoryRecall).
    @State private var recall = PaletteHistoryRecall()
    /// Hands the arrows back to the results a moment after an entry shows.
    @State private var recallTimer: Task<Void, Never>?
    /// ↵ that came before the window's title did, and the result it was for.
    @State private var pendingReturn: (entryID: String, modifiers: SwiftUI.EventModifiers)?
    /// False while the palette is closed, so the last search never shows for a frame on the next open.
    @State private var appeared = false
    @FocusState private var focused: Bool
    /// Bumped to put the keyboard in the unlock row's password field.
    @State private var unlockFocusRequest = 0
    /// The item whose actions are listed (→ / Tab), or nil for the results.
    @State private var actionsFor: VaultItem?
    /// The generator row's current value, remade when the request changes or on ⌘R.
    @State private var generated = ""
    /// Shown for a moment after a copy, before the palette goes.
    @State private var flash: String?
    /// Control+Return never reaches the field's key handler: macOS opens the text menu (Cut, Copy, Paste) instead.
    @State private var controlReturn = ControlReturnMonitor()
    /// ⌃⌘C / ⌥⌘C / ⌘C / ⌃⌘N: the palette's copy keys, caught before the Item menu or the field sees them.
    @State private var copyKeys = PaletteCopyMonitor()
    /// The modifiers held right now; when exactly one hint in the footer takes them, it lights up.
    @State private var modifierKeys = PaletteModifierMonitor()
    @State private var heldModifiers: NSEvent.ModifierFlags = []
    /// The tools that are on (Settings › Tools), read again at every opening.
    @State private var toolRegistry = PaletteToolSettings.registry
    /// Each tool's last answer (by tool id) and the query it was for: rows are shown (and run) only while the query is
    /// still that one.
    @State private var toolAnswers: [String: (key: String, section: ToolSection)] = [:]
    /// The palette's Tools (Esc, or their own shortcut) instead of the vault: tool prefixes (`clip `) work only here.
    @State private var toolsMode = false
    /// A VoiceOver announcement waiting for typing to settle (see `announceSoon`).
    @State private var pendingAnnouncement: Task<Void, Never>?

    enum Entry: Identifiable {
        case item(VaultItem)
        case command(PaletteCommand)
        case generated(PaletteGenerate)
        case ssh(SSHPaletteChoice)
        /// A row of a palette tool (`clip ` …).
        case tool(ToolResult)
        var id: String {
            switch self {
            case .item(let i): "i-" + i.id
            case .command(let c): "c-" + c.id
            case .generated: "generated"
            case .ssh(let choice): choice.id
            case .tool(let result): "t-" + result.id
            }
        }
    }

    struct Section {
        let title: String
        let entries: [Entry]
    }

    /// Called from another app: the page's (or app's) logins, which go first; ↵ types the login into it.
    private var context: ForegroundContext? { model.foreground }

    private var scopeAccounts: [(id: String, email: String)] {
        model.accounts.count > 1 ? model.accounts.map { (id: $0.id, email: $0.email) } : []
    }

    private var parsed: PaletteQuery {
        PaletteQuery((scopeTokens + [query]).joined(separator: " "), folders: model.folders.map(\.name), accounts: scopeAccounts)
    }

    /// In Tools, the tools the field's text is for: the one whose prefix starts it (`clip …`), or those that answer
    /// text without a prefix (the calculator).
    private var toolRoute: ToolRoute? {
        toolsMode && actionsFor == nil ? toolRegistry.route(query) : nil
    }

    /// The tools a route asks, in the order their sections show, and what they're asked.
    private static func asked(_ route: ToolRoute) -> (tools: [any PaletteTool], query: ToolQuery) {
        switch route {
        case .prefixed(let tool, let query): ([tool], query)
        case .unprefixed(let tools, let query): (tools, query)
        }
    }

    /// Identifies a tools question: the opening (so each one asks afresh) plus the tools, the prefix and the text.
    private var toolKey: String {
        "\(model.quickSearchNonce)|" + (toolRoute.map { route in
            let (tools, query) = Self.asked(route)
            return tools.map(\.id).joined(separator: ",") + "|" + (query.prefix ?? "") + "|" + query.text
        } ?? "")
    }

    /// Asks the tools of the current question again and replaces their answers in place (same key: nothing flickers).
    private func reaskTools() async {
        guard let route = toolRoute else { return }
        let key = toolKey
        let (tools, question) = Self.asked(route)
        for tool in tools {
            let section = await tool.results(for: question)
            guard toolKey == key else { return }
            toolAnswers[tool.id] = (key, section)
        }
    }

    /// What the tools of the current question say about how to write it ("$pesel …"): shown under the field, not as rows.
    private var toolNotes: [String] {
        guard toolsMode, actionsFor == nil, let route = toolRoute else { return [] }
        let key = toolKey
        return Self.asked(route).tools.compactMap { tool in
            guard let answer = toolAnswers[tool.id], answer.key == key else { return nil }
            return answer.section.note
        }
    }

    /// The vault is locked: the unlock row shows, except in Tools.
    private var showsUnlockRow: Bool {
        !model.isUnlocked && !parsed.commandsOnly && !toolsMode
    }

    /// To Tools, with an empty field (their shortcut while the palette is open over the vault). Off in Settings: never.
    private func enterTools(typing text: String = "") {
        guard PaletteToolSettings.isEnabled else { return }
        actionsFor = nil
        scopeTokens = []
        toolsMode = true
        query = text
        index = 0
        focused = true
    }

    /// Back over the vault (the palette's shortcut while Tools are open): locked, the keyboard goes to the password.
    private func leaveTools() {
        toolsMode = false
        query = ""
        index = 0
        if showsUnlock { unlockFocusRequest += 1 } else { focused = true }
    }

    /// A finished scope (followed by a space, or a leading `>`) leaves the field and becomes a chip.
    private func promoteScopes() {
        // Tools have no scopes: `clip #x` stays text.
        guard !toolsMode else { return }
        if query.hasPrefix(">"), !scopeTokens.contains(">") {
            scopeTokens.insert(">", at: 0)
            query.removeFirst()
        }
        guard query.contains(" ") else { return }
        var words = query.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        let last = words.removeLast() // still being typed
        var kept: [String] = []
        for word in words where !word.isEmpty {
            if !PaletteQuery(word, folders: model.folders.map(\.name), accounts: scopeAccounts).scopes.isEmpty {
                scopeTokens.append(word)
            } else {
                kept.append(word)
            }
        }
        let rebuilt = (kept + [last]).joined(separator: " ")
        if rebuilt != query { query = kept.isEmpty ? last : rebuilt }
    }

    private var generateRequest: PaletteGenerate? {
        guard model.isUnlocked, actionsFor == nil else { return nil }
        return PaletteGenerate.parse(parsed.text)
    }

    /// The results, in sections: generator, this page's logins, items (with "Show all" when there are more), commands.
    private var sections: [Section] {
        if let item = actionsFor {
            return [Section(title: item.name, entries: itemActions(item).map(Entry.command))]
        }
        // Tools: a tool's answer (none until it comes), or how to ask one; nothing of the vault.
        if toolsMode {
            let hint = Section(title: String(localized: "Tools"), entries: [.tool(ToolResult(
                id: "hint", title: String(localized: "Type a tool's word and a space, like “clip ”"), symbol: "wand.and.stars", perform: nil))])
            guard let route = toolRoute else { return [hint] }
            let key = toolKey
            let answered = Self.asked(route).tools.compactMap { tool -> Section? in
                guard let answer = toolAnswers[tool.id], answer.key == key, !answer.section.rows.isEmpty else { return nil }
                return Section(title: answer.section.title, entries: answer.section.rows.map(Entry.tool))
            }
            // Text without a prefix that no tool answers (not an expression): how to ask one — once every tool has said
            // so, so the rows don't flicker to the hint while the next answer is on its way.
            if case .unprefixed(let tools, _) = route, answered.isEmpty, toolNotes.isEmpty,
               tools.allSatisfy({ toolAnswers[$0.id]?.key == key }) { return [hint] }
            return answered
        }
        let pq = parsed
        var out: [Section] = []
        if let generate = generateRequest { out.append(Section(title: String(localized: "Generator"), entries: [.generated(generate)])) }

        var shownItems = 0
        var totalItems = 0
        if model.isUnlocked, !pq.commandsOnly {
            let recents = PaletteRecents.ids
            let live = model.items.filter { !$0.isDeleted && !$0.isArchived && pq.admits($0) }
            var site: [VaultItem] = []
            if let context {
                let titled = model.titleMatches(in: context).map { model.items[$0.index] }
                let titledIDs = Set(titled.map(\.id))
                let candidates = (titled + context.items(in: model).filter { !titledIDs.contains($0.id) }).prefix(6).filter(pq.admits)
                site = pq.text.isEmpty ? candidates : PaletteRank.rank(candidates, pq.text, recents: recents)
            }
            if !site.isEmpty {
                out.append(Section(title: context?.host != nil ? String(localized: "On \(context!.label)") : String(localized: "For \(context!.label)"),
                                   entries: site.map(Entry.item)))
            }
            let siteIDs = Set(site.map(\.id))
            let rest = live.filter { !siteIDs.contains($0.id) }
            var picked: [VaultItem]
            var title: String
            if pq.text.isEmpty && pq.scopes.isEmpty {
                // Nothing typed: what was used lately, then favorites.
                let byID = Dictionary(rest.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                let recent = recents.compactMap { byID[$0] }
                let favorites = rest.filter { $0.favorite && !recents.contains($0.id) }
                picked = Array((recent + favorites).prefix(site.isEmpty ? 5 : 3))
                totalItems = picked.count
                title = recent.isEmpty ? String(localized: "Suggestions") : String(localized: "Recent")
            } else {
                let ranked = pq.text.isEmpty ? rest.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    : PaletteRank.rank(rest, pq.text, recents: recents)
                totalItems = ranked.count
                picked = Array(ranked.prefix(max(3, 7 - site.count)))
                title = String(localized: "Items")
            }
            shownItems = picked.count
            var entries = picked.map(Entry.item)
            if totalItems > shownItems, !pq.text.isEmpty {
                let text = pq.text
                entries.append(.command(PaletteCommand(id: "show-all", title: String(localized: "Show all \(totalItems) results in the vault"),
                                                       symbol: "list.bullet", shortcut: nil) {
                    model.bringToFront()
                    model.requestedFilter = text
                    close()
                }))
            }
            if !entries.isEmpty { out.append(Section(title: title, entries: entries)) }
            totalItems += site.count
        }

        var commands: [PaletteCommand] = []
        let all = Self.commands(model: model, close: close)
        if pq.commandsOnly {
            commands = pq.text.isEmpty ? all : all.filter { $0.matches(pq.text) }
        } else if pq.text.isEmpty {
            if pq.scopes.isEmpty { commands = all.filter { ["new-login", "generator", "watchtower", "lock"].contains($0.id) } }
        } else {
            commands = Array(all.filter { $0.matches(pq.text) }.prefix(5))
            // Nothing in the vault by that name: offer to make it. First only when no command matches either, so Return on
            // "unlock with pin" opens that setting rather than saving a login with that name.
            if model.isUnlocked, totalItems == 0, generateRequest == nil, let prefill = PaletteCreate.prefill(pq.text) {
                commands.insert(PaletteCommand(id: "create-typed", title: String(localized: "New Login “\(prefill.name)”"),
                                               symbol: "plus.circle", shortcut: nil) {
                    model.bringToFront()
                    model.beginEditing(EditRequest(mode: .create(.login), prefill: prefill))
                }, at: commands.isEmpty ? 0 : commands.count)
            }
        }
        if !commands.isEmpty { out.append(Section(title: String(localized: "Commands"), entries: commands.map(Entry.command))) }
        if let ssh = sshRequestSection { out.insert(ssh, at: 0) }
        return out
    }

    /// A waiting SSH signature stays above search results. Return runs the first choice.
    private var sshRequestSection: Section? {
        guard actionsFor == nil, let prompt = model.sshAgent?.pending, let agent = model.sshAgent else { return nil }
        let q = parsed.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let blob = "\(prompt.headline) \(prompt.toolChain) \(prompt.keyName) ssh sign request"
        guard q.isEmpty || blob.localizedCaseInsensitiveContains(q) else { return nil }
        let lead = agent.pendingLeadsWithUntilLock ? SSHGrant.untilLock : SSHGrant.once
        var grants: [(SSHGrant, LocalizedStringKey, String, String)] = [
            (.once, "Allow Once", String(localized: "Allow Once"), "checkmark.circle"),
            (.tenMinutes, "Allow for 10 Minutes", String(localized: "Allow for 10 Minutes"), "clock"),
            (.untilLock, "Trust Until Lock", String(localized: "Trust Until Lock"), "lock.open"),
            (.always, "Always Allow", String(localized: "Always Allow"), "checkmark.seal"),
        ]
        if let first = grants.firstIndex(where: { $0.0 == lead }) {
            grants.insert(grants.remove(at: first), at: 0)
        }
        var choices = grants.enumerated().map { index, grant in
            SSHPaletteChoice(id: "ssh-\(index)", prompt: prompt, title: grant.1, spokenTitle: grant.2, symbol: grant.3, showsIdentity: index == 0) {
                agent.choose(.allow(grant.0), promptID: prompt.id)
                close()
            }
        }
        choices.append(SSHPaletteChoice(id: "ssh-deny", prompt: prompt, title: "Deny", spokenTitle: String(localized: "Deny"),
                                        symbol: "xmark.circle", showsIdentity: false) {
            agent.choose(.deny, promptID: prompt.id)
            close()
        })
        return Section(title: String(localized: "SSH request"), entries: choices.map(Entry.ssh))
    }

    private var entries: [Entry] { sections.flatMap(\.entries) }

    private var highlightedEntry: Entry? {
        let list = entries
        return list.indices.contains(index) ? list[index] : nil
    }

    /// The palette itself: field, results, hints.
    private var card: some View {
        // Rows, keyboard hints and scrolling must describe the same ranked results.
        let groups = sections
        let flat = groups.flatMap(\.entries)
        let dark = scheme == .dark
        return VStack(spacing: 0) {
            searchBar
            .padding(.horizontal, 18)
            .frame(height: 54)
            paletteDivider

            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !toolsMode {
                FrontTabMatchPrompt(horizontalPadding: 14)
            }
            // How to write what is typed (a tool's note): only to read, so it is no row and can't be picked.
            let notes = toolNotes
            if !notes.isEmpty {
                ToolNotes(notes: notes)
                paletteDivider
            }
            results(groups, flat: flat)
                .modifier(PanelDrag())
            paletteDivider
            footer(flat)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .modifier(PanelDrag())
        }
        .frame(width: 704)
        .background {
            Group {
                if reduceTransparency {
                    (dark ? Color(red: 0.14, green: 0.145, blue: 0.165) : Color(red: 0.98, green: 0.98, blue: 0.99))
                        .modifier(PanelDrag())
                } else {
                    ZStack {
                        PaletteBackdrop(dark: dark)
                        if !dark { Color.white.opacity(0.62).allowsHitTesting(false) }
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 22, style: .continuous))
        }
        .animation(Motion.animation(.spring(duration: 0.34, bounce: 0.12)), value: index)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.primary.opacity(dark ? 0.14 : 0.08), lineWidth: 0.5))
        .opacity(appeared ? 1 : 0)
    }

    var body: some View {
        card
        .onGeometryChange(for: CGSize.self) { $0.size } action: { sizeChanged($0) }
        .frame(maxWidth: .infinity, alignment: .top)
        .onChange(of: model.quickSearchNonce, initial: true) {
            toolRegistry = PaletteToolSettings.registry
            toolAnswers = [:]
            toolsMode = model.paletteStartsInTools && PaletteToolSettings.isEnabled
            query = initialQuery; scopeTokens = []; index = 0
            pointer.hold(at: NSEvent.mouseLocation)
            chosenItemID = nil; pendingReturn = nil
            recall.reset(); recallTimer?.cancel()
            promoteScopes()
            // Real opens bump quickSearchNonce in show(). Skip focus on the prepare() prebuild
            // (nonce still 0): focusing the SecureField here makes AppKit order the hidden
            // panel front — the 0.8.1 / #176 unlock-focus regression on cold launch.
            if model.quickSearchNonce > 0 {
                // Locked: nothing to search until it's open, so the keyboard goes to the master password.
                if showsUnlock && !toolsMode { unlockFocusRequest += 1 } else { focused = true }
            }
            actionsFor = nil; flash = nil
            regenerate()
            if initialActions {
                // After the query has settled (changing it closes the actions).
                Task { @MainActor in
                    if case .item(let item)? = entries.first { actionsFor = item; index = 0 }
                }
            }
            appeared = true // the pop-in is PaletteContainer's
            // VoiceOver reads the field first; then, without cutting it off, the result Return would run.
            if model.quickSearchNonce > 0 { announceSoon(after: .milliseconds(700), priority: .low) }
        }
        .onChange(of: model.quickSearchDismissNonce) { _, dismissed in
            guard dismissed == model.quickSearchNonce else { return }
            recordHistory()
            focused = false
            for tool in toolRegistry.tools { tool.sessionDidEnd() }
            pendingAnnouncement?.cancel(); pendingAnnouncement = nil
            appeared = false
        }
        .onChange(of: query) {
            index = 0
            pointer.hold(at: NSEvent.mouseLocation)
            chosenItemID = nil
            pendingReturn = nil
            actionsFor = nil
            promoteScopes()
            recall.fieldChanged(historyEntries, to: fieldEntry)
            announceSoon()
        }
        .onChange(of: scopeTokens) {
            index = 0; chosenItemID = nil; pendingReturn = nil; pointer.hold(at: NSEvent.mouseLocation)
            recall.fieldChanged(historyEntries, to: fieldEntry)
            announceSoon()
        }
        .onChange(of: toolsMode, initial: true) { _, on in
            model.paletteInTools = on
            // The apps tool scans on its first use of Tools, not at launch.
            if on { for tool in toolRegistry.tools { tool.toolsDidOpen() } }
            // The file search asks for its folders once, on the first use of Tools: the palette steps aside for the
            // system's folder picker and comes back in Tools.
            if on, toolRegistry.tools.contains(where: { $0.id == "files" }), FileSearchAccess.needsFirstAsk {
                FileSearchAccess.markAsked()
                close()
                Task { @MainActor in
                    FileSearchAccess.ask(for: FileSearchAccess.folders.first { !FileSearchAccess.hasAccess($0) })
                    model.openPaletteTools()
                }
            }
        }
        .onChange(of: model.paletteToolsRequest) { enterTools() }
        // New exchange rates: the open question is asked again ("Fetching rates…" becomes the conversion).
        .onReceive(NotificationCenter.default.publisher(for: .paletteToolsAnswersChanged)) { _ in
            Task { @MainActor in await reaskTools() }
        }
        .onChange(of: model.paletteVaultRequest) { leaveTools() }
        // Asks the tools when the query changes, all at once; each answer shows as it comes. A late answer for an older
        // query is never shown (its key differs).
        .task(id: toolKey) {
            guard let route = toolRoute else { return }
            let key = toolKey
            let (tools, question) = Self.asked(route)
            await withTaskGroup(of: (String, ToolSection).self) { group in
                for tool in tools { group.addTask { (tool.id, await tool.results(for: question)) } }
                for await (id, section) in group {
                    guard !Task.isCancelled else { return }
                    toolAnswers[id] = (key, section)
                }
            }
        }
        // The window's title came in and put its login first.
        .onChange(of: context?.title) { _, title in
            guard title != nil, actionsFor == nil else { return }
            pointer.hold(at: NSEvent.mouseLocation)
            keepChoice()
            announceSoon()
        }
        .onChange(of: generateRequest) { regenerate() }
        // Unlocked from here: back to the search field.
        .onChange(of: model.isUnlocked) { _, open in
            guard open else { return }
            focused = true
            // Rules live in the vault, so the title wasn't asked for while locked.
            if model.quickSearchDismissNonce != model.quickSearchNonce { model.readWindowTitle() }
            announceSoon()
        }
        .onAppear {
            controlReturn.onFire = { run($0) }
            controlReturn.start()
            copyKeys.onFire = { copyHighlighted($0) }
            copyKeys.start()
            heldModifiers = NSEvent.modifierFlags.intersection([.shift, .control, .option, .command])
            modifierKeys.onChange = { flags in if heldModifiers != flags { heldModifiers = flags } }
            modifierKeys.start()
        }
        .onDisappear {
            controlReturn.stop()
            copyKeys.stop()
            modifierKeys.stop()
            heldModifiers = []
        }
    }

    // MARK: Pieces

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 17)).foregroundStyle(.secondary)
            if toolsMode {
                ScopeChip(scope: PaletteQuery.Scope(label: String(localized: "Tools"), symbol: "wand.and.stars", token: "tools"))
            }
            ForEach(parsed.scopes) { scope in
                ScopeChip(scope: scope) { scopeTokens.removeAll { $0 == scope.token }; focused = true }
            }
            TextField(toolsMode ? LocalizedStringKey("Search apps and files, calculate, or type clip and a space") : LocalizedStringKey("Search or run a command"), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 19))
                .focused($focused)
                .accessibilityHint(Text("Up and Down Arrow choose a result. Return opens it, Right Arrow lists what you can do with it."))
                .onKeyPress(keys: [.upArrow, .downArrow]) { press in arrow(up: press.key == .upArrow, press.modifiers) }
                .onKeyPress(.escape) {
                    if actionsFor != nil { closeActions() }
                    else { close() }
                    return .handled
                }
                .onKeyPress(.tab) { openActions() ? .handled : .ignored }
                .onKeyPress(.rightArrow) { openActions() ? .handled : .ignored }
                .onKeyPress(.leftArrow) {
                    guard actionsFor != nil else { return .ignored }
                    closeActions()
                    return .handled
                }
                .onKeyPress(.return, phases: .down) { press in run(press.modifiers); return .handled }
                // ⌫ in an empty field takes the last chip back.
                .onKeyPress(.delete) {
                    guard query.isEmpty, !scopeTokens.isEmpty else { return .ignored }
                    scopeTokens.removeLast()
                    return .handled
                }
                .onKeyPress(phases: .down) { press in commandKey(press) }
            if let context {
                ContextChip(context: context)
            } else if model.sessions.count > 1 {
                Text("\(model.sessions.count) accounts")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Color.primary.opacity(0.06), in: .capsule)
            }
        }
    }

    /// The vault is locked and the query isn't commands-only: the unlock row (with its password field) leads.
    private var showsUnlock: Bool { !model.isUnlocked && !parsed.commandsOnly && model.unlockTarget != nil }

    /// The results scroll once they're taller than this (an identity's actions, a long command list).
    private static let resultsMaxHeight: CGFloat = 430

    private func results(_ sections: [Section], flat: [Entry]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                resultRows(sections, flat: flat)
            }
            .thinScroller()
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: Self.resultsMaxHeight)
            .fixedSize(horizontal: false, vertical: true) // as tall as the rows, up to the limit
            .onChange(of: index) { _, i in
                if flat.indices.contains(i) { proxy.scrollTo(flat[i].id) }
            }
        }
    }

    private func resultRows(_ sections: [Section], flat: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if showsUnlockRow {
                // Esc in the password field closes the palette, like everywhere else (Tools open only with their shortcut).
                PaletteUnlock(focusRequest: unlockFocusRequest) { false }
            }
            ForEach(Array(flat.enumerated()), id: \.element.id) { i, entry in
                header(at: i, in: sections)
                Group {
                    switch entry {
                    case .item(let item):
                        ItemLine(item: item, selected: i == index && showsSelection, highlight: parsed.text)
                    case .command(let command):
                        CommandLine(command: command, selected: i == index && showsSelection)
                    case .generated(let request):
                        GeneratedLine(request: request, value: generated, selected: i == index && showsSelection)
                    case .ssh(let choice):
                        SSHPaletteLine(choice: choice, selected: i == index && showsSelection)
                    case .tool(let result):
                        ToolLine(result: result, selected: i == index && showsSelection)
                    }
                }
                .contentShape(.rect)
                .onTapGesture {
                    index = i
                    rememberChoice()
                    // ⌥-click on an item opens it in the vault window, to edit or look closer; Return keeps ⌥ for the password.
                    if NSEvent.modifierFlags.contains(.option), case .item(let item) = entry {
                        finish(item) { model.showItem(item.id) }
                    } else {
                        run([])
                    }
                }
                .onContinuousHover { phase in
                    if case .active = phase, pointer.allows(at: NSEvent.mouseLocation), index != i { index = i; chosenItemID = nil }
                }
                // One element per result. Pressing it with VoiceOver only highlights it, so the panel stays open and
                // Return or the copy keys in the field act on it; what it can do is in its actions (VO-⌘-Space).
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: spokenLabel(entry)))
                .accessibilityAddTraits(i == index ? [.isButton, .isSelected] : .isButton)
                .accessibilityHint(Text("Highlights this result for Return and the copy keys."))
                .accessibilityAction(.default) { highlight(i) }
                .accessibilityActions { rowActions(entry) }
            }
            if model.isUnlocked && flat.isEmpty && !toolsMode {
                Text("Nothing matches “\(parsed.text)”").font(.system(size: 13)).foregroundStyle(.secondary).padding(14)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Results"))
        .animation(.snappy(duration: 0.18), value: index)
        .animation(.snappy(duration: 0.2), value: actionsFor?.id)
    }

    /// The section that starts at entry `i`, and whether it's the first.
    private func sectionStarting(at i: Int, in sections: [Section]) -> (section: Section, first: Bool)? {
        var start = 0
        for (n, section) in sections.enumerated() {
            if i == start, !section.entries.isEmpty { return (section, n == 0) }
            start += section.entries.count
        }
        return nil
    }

    @ViewBuilder private func header(at i: Int, in sections: [Section]) -> some View {
        if let (section, first) = sectionStarting(at: i, in: sections) {
            if actionsFor != nil {
                // The item's actions: its name, and the way back.
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                    Text(verbatim: section.title).lineLimit(1)
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.top, 4).padding(.bottom, 2)
                .contentShape(.rect)
                .onTapGesture { closeActions() }
            } else {
                sectionLabel(section.title, first: first)
            }
        }
    }

    private var paletteDivider: some View {
        Rectangle().fill(Color.primary.opacity(0.10))
            .frame(height: 0.5).padding(.horizontal, 18)
            .accessibilityHidden(true)
    }

    /// What the keys do for the highlighted entry (the rows stay clean); after a copy, what was copied.
    private func footer(_ entries: [Entry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let flash {
                Label { Text(verbatim: flash) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    .font(.system(size: 12, weight: .medium))
                    .transition(.opacity)
            } else {
                selectionHints(entries)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.animation(.spring(duration: 0.34, bounce: 0.12)), value: flash)
        .animation(Motion.animation(.spring(duration: 0.34, bounce: 0.12)), value: index)
        .animation(Motion.animation(.spring(duration: 0.34, bounce: 0.12)), value: actionsFor?.id)
    }

    @ViewBuilder private func selectionHints(_ entries: [Entry]) -> some View {
        let current = entries.indices.contains(index) ? entries[index] : nil
        switch current {
        case .item(let item)?:
            HStack(spacing: 16) {
                hint(primaryHint(item))
                Spacer(minLength: 12)
                // The copy keys (⌃⌘C / ⌥⌘C / ⌘C) still work here; they are listed in the item's actions (→).
                hint(PaletteHint(keys: "→", label: "More"))
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    HStack(spacing: 16) { hints(itemShortcuts(item)) }.fixedSize()
                    Spacer(minLength: 16)
                    submitNote(item).fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) { itemShortcutHints(item) }
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        case .generated?:
            HStack(spacing: 16) { hints(shownHints) }
        case .command?:
            HStack(spacing: 16) { hints(shownHints) }
        case .ssh?:
            hints(shownHints)
        case .tool?:
            HStack(spacing: 16) { hints(shownHints) }
        case nil:
            EmptyView()
        }
    }

    /// Every hint the footer shows for the highlighted row, in order.
    private var shownHints: [PaletteHint] {
        switch entries.indices.contains(index) ? entries[index] : nil {
        case .item(let item)?:
            return [primaryHint(item), PaletteHint(keys: "→", label: "More")] + itemShortcuts(item)
        case .generated?:
            return [PaletteHint(keys: "↵", label: "Copy"), PaletteHint(keys: "⌘↵", label: "Save as login"),
                    PaletteHint(keys: "⌘R", label: "New")]
        case .command?:
            return [PaletteHint(keys: "↵", label: actionsFor != nil ? "Run" : "Open")]
                + (actionsFor != nil ? [PaletteHint(keys: "←", label: "Back")] : [])
        case .ssh(let choice)?:
            return [PaletteHint(keys: "↵", label: choice.title)]
        case .tool(let result)?:
            return (result.perform != nil ? [PaletteHint(keys: "↵", label: "\(result.returnTitle ?? String(localized: "Run"))")] : [])
                + (result.alternate.map { [PaletteHint(keys: "⌥↵", label: "\($0.title)")] } ?? [])
        case nil:
            return []
        }
    }

    /// The keys of the one hint the held modifiers lead to: modifiers held, and exactly one usable hint asks for
    /// exactly those. Nothing when none or several do.
    private enum HeldVariant { case plain, submit, copy }

    private var soleHeldHint: (keys: String, variant: HeldVariant)? {
        guard !heldModifiers.isEmpty else { return nil }
        let exact = shownHints.filter { $0.enabled && $0.modifiers == heldModifiers }
        if exact.count == 1 { return (exact[0].keys, .plain) }
        guard exact.isEmpty else { return nil }
        // ⇧ on top of a typing hint's keys: the same hint, and Return after typing.
        if heldModifiers.contains(.shift) {
            let unshifted = heldModifiers.subtracting(.shift)
            let submitting = shownHints.filter { $0.enabled && $0.submits && $0.modifiers == unshifted }
            return submitting.count == 1 ? (submitting[0].keys, .submit) : nil
        }
        // ⌘ on top of ⌃ or ⌥: that field's copy key (⌃⌘C, ⌥⌘C) in the hint's place.
        if heldModifiers.contains(.command) {
            let plain = heldModifiers.subtracting(.command)
            let copying = shownHints.filter { $0.enabled && $0.copy != nil && !plain.isEmpty && $0.modifiers == plain }
            return copying.count == 1 ? (copying[0].keys, .copy) : nil
        }
        return nil
    }

    private func primaryHint(_ item: VaultItem) -> PaletteHint {
        if let context, item.kind == .login {
            if let rule = model.titleRule(for: item, in: context) {
                return PaletteHint(keys: "↵", label: "Type \(rule.keysText) into \(context.app)", submits: true)
            }
            return PaletteHint(keys: "↵", label: "Type into \(context.app)", submits: true)
        }
        return PaletteHint(keys: "↵", label: "Open")
    }

    private func itemShortcuts(_ item: VaultItem) -> [PaletteHint] {
        if context != nil, item.kind == .login {
            // Like the copy keys: always all three, in the same places; one the login can't type is greyed out.
            return [PaletteHint(keys: "⌃↵", label: "Username", enabled: item.username != nil, submits: true,
                                copy: ("⌃⌘C", "Copy username")),
                    PaletteHint(keys: "⌥↵", label: "Password", enabled: item.password != nil, submits: true,
                                copy: ("⌥⌘C", "Copy password")),
                    PaletteHint(keys: "⌘↵", label: "Code", enabled: item.totp != nil, submits: true,
                                copy: ("⌘C", "Copy code"))]
                + (item.sshURL != nil ? [PaletteHint(keys: "⌘O", label: "Connect with SSH")] : [])
        }
        return [PaletteHint(keys: "⌃↵", label: "Copy username", enabled: item.kind == .login && item.username?.isEmpty == false,
                            copy: ("⌃⌘C", "Copy username")),
                PaletteHint(keys: "⌥↵", label: "Copy password", enabled: item.password != nil, copy: ("⌥⌘C", "Copy password")),
                PaletteHint(keys: "⌘↵", label: "Copy code", enabled: item.totp != nil),
                item.kind == .login && item.sshURL != nil ? PaletteHint(keys: "⌘O", label: "Connect with SSH")
                    : PaletteHint(keys: "⇧↵", label: "Open website", enabled: item.host != nil)]
    }

    @ViewBuilder private func itemShortcutHints(_ item: VaultItem) -> some View {
        hints(itemShortcuts(item))
        submitNote(item)
    }

    /// Over another app: Shift also presses Return after typing. On the right of the second line when it fits.
    @ViewBuilder private func submitNote(_ item: VaultItem) -> some View {
        if context != nil, item.kind == .login {
            Text("Hold ⇧ to submit")
                .font(.system(size: 12)).foregroundStyle(.primary.opacity(0.8))
        }
    }

    @ViewBuilder private func hints(_ list: [PaletteHint]) -> some View {
        ForEach(list.indices, id: \.self) { hint(list[$0]) }
    }

    private func hint(_ hint: PaletteHint) -> some View {
        let held = soleHeldHint
        let lit = hint.keys == held?.keys
        switch lit ? held?.variant : nil {
        case .submit?:
            return footerHint(hint.withShift, hint.label, enabled: hint.enabled, lit: true, suffix: " + Enter")
        case .copy?:
            let copy = hint.copy!
            return footerHint(copy.keys, copy.label, enabled: hint.enabled, lit: true)
        default:
            // ⌘ alone leads to the code both ways: ⌘↵ and ⌘C.
            let also = lit && hint.modifiers == .command ? hint.copy : nil
            return footerHint(hint.keys, hint.label, enabled: hint.enabled, lit: lit, also: also)
        }
    }

    private func sectionLabel(_ title: String, first: Bool) -> some View {
        Text(verbatim: title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.top, first ? 4 : 10).padding(.bottom, 2)
    }

    /// `lit`: the held modifiers lead to this hint and no other, so it turns orange — the key to press next.
    private func footerHint(_ keys: String, _ label: LocalizedStringKey, enabled: Bool = true, lit: Bool = false,
                            suffix: String? = nil, also: (keys: String, label: LocalizedStringKey)? = nil) -> some View {
        let style = lit ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.primary.opacity(0.8))
        return HStack(spacing: 6) {
            Keycap(keys: keys, lit: lit)
            (Text(label) + Text(verbatim: suffix ?? "")).font(.system(size: 12))
                .foregroundStyle(style)
                .lineLimit(1).truncationMode(.middle)
            if let also {
                Text(verbatim: "/").font(.system(size: 12)).foregroundStyle(style)
                Keycap(keys: also.keys, lit: lit)
                Text(also.label).font(.system(size: 12))
                    .foregroundStyle(style)
                    .lineLimit(1).fixedSize()
            }
        }
        .opacity(enabled ? 1 : 0.35)
        .animation(Motion.animation(.easeOut(duration: 0.12)), value: lit)
    }

    // MARK: Keys

    /// ↑ / ↓: through the history while the field is empty or shows an entry from it, else through the results.
    /// ⌥↑ / ⌥↓ always go through the history (in an item's actions they move as ↑ / ↓ do).
    private func arrow(up: Bool, _ modifiers: SwiftUI.EventModifiers) -> KeyPress.Result {
        let always = modifiers.contains(.option)
        if actionsFor == nil {
            if recallHistory(older: up, always: always) { return .handled }
            if always { return .handled }
        }
        move(up ? -1 : 1)
        return .handled
    }

    /// The history of the mode the palette is in: Tools, or the vault (only while it is open).
    private var historyEntries: [PaletteHistoryEntry] {
        toolsMode ? model.paletteToolsHistory.entries : model.isUnlocked ? model.paletteVaultHistory.entries : []
    }

    /// What the field holds, chips included, as the history keeps it.
    private var fieldEntry: PaletteHistoryEntry { PaletteHistoryEntry(tokens: scopeTokens, text: query) }

    /// While ↑ / ↓ go through the history no row is shown as chosen, unless there is just one (the arrows stay put).
    private var showsSelection: Bool { !recall.isBrowsing || entries.count == 1 }

    /// Puts the previous (older) or next entry in the field. False when the arrow isn't for the history.
    private func recallHistory(older: Bool, always: Bool) -> Bool {
        let list = historyEntries
        guard let entry = older ? recall.previous(list, showing: fieldEntry, always: always)
                                : recall.next(list, showing: fieldEntry, always: always) else { return false }
        scopeTokens = entry.tokens
        query = entry.text
        startBrowsingWindow()
        return true
    }

    /// After a moment with more than one result, the arrows go back to the results and the first one lights up.
    private func startBrowsingWindow() {
        recallTimer?.cancel()
        recallTimer = Task { @MainActor in
            try? await Task.sleep(for: PaletteHistoryRecall.browsingWindow)
            while !Task.isCancelled, recall.isBrowsing {
                if entries.count > 1 {
                    recall.endBrowsing()
                    index = 0
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    /// Every way of closing the palette ends here: what the field held goes first in its mode's history. Over a locked
    /// vault nothing is kept.
    private func recordHistory() {
        if toolsMode { model.paletteToolsHistory.record(fieldEntry) }
        else if model.isUnlocked { model.paletteVaultHistory.record(fieldEntry) }
        recall.reset()
        recallTimer?.cancel()
    }

    private func move(_ delta: Int) {
        let count = entries.count
        guard count > 0 else { return }
        index = (index + delta + count) % count
        pointer.hold(at: NSEvent.mouseLocation) // the list may scroll under the pointer
        rememberChoice()
        announceHighlighted()
    }

    private func rememberChoice() {
        if case .item(let item)? = highlightedEntry { chosenItemID = item.id } else { chosenItemID = nil }
    }

    /// Follows the chosen item to its new row.
    private func keepChoice() {
        guard let chosenItemID else { return }
        index = entries.firstIndex { if case .item(let item) = $0 { item.id == chosenItemID } else { false } } ?? 0
    }

    /// ⌘1–⌘9 run that result; ⌘R makes a new generated value.
    private func commandKey(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers == .command else { return .ignored }
        if press.characters == "r", generateRequest != nil { regenerate(); return .handled }
        if press.characters == "o", connect() { return .handled } // a server
        if let n = Int(press.characters), (1...9).contains(n), n <= entries.count {
            index = n - 1
            rememberChoice()
            run([])
            return .handled
        }
        return .ignored
    }

    /// → / Tab on an item: its actions. False when the highlighted entry isn't an item.
    private func openActions() -> Bool {
        guard actionsFor == nil, case .item(let item)? = highlightedEntry else { return false }
        withAnimation(.snappy(duration: 0.2)) { actionsFor = item }
        index = 0
        announceHighlighted(lead: String(localized: "Actions for \(item.name)"))
        return true
    }

    private func closeActions() {
        guard let item = actionsFor else { return }
        withAnimation(.snappy(duration: 0.2)) { actionsFor = nil }
        index = entries.firstIndex { if case .item(let i) = $0 { i.id == item.id } else { false } } ?? 0
        announceHighlighted()
    }

    private func regenerate() { generated = generateRequest?.generate() ?? "" }

    // MARK: VoiceOver

    /// What VoiceOver says for a result: the words on its row ("GitHub, jane@example.com").
    private func spokenLabel(_ entry: Entry) -> String {
        switch entry {
        case .item(let item):
            guard let detail = item.username ?? item.host, !detail.isEmpty else { return item.name }
            return "\(item.name), \(detail)"
        case .command(let command):
            return command.detail.map { "\(command.title), \($0)" } ?? command.title
        case .generated(let request):
            return String(localized: "New password, \(request.title)")
        case .tool(let result):
            guard let detail = result.subtitle, !detail.isEmpty else { return result.title }
            return "\(result.title), \(detail)"
        case .ssh(let choice):
            guard choice.showsIdentity else { return choice.spokenTitle }
            let p = choice.prompt
            return "\(p.headline), \(String(localized: "via \(p.toolChain) · \(p.keyName)")), \(choice.spokenTitle)"
        }
    }

    /// The highlighted result and where it is ("GitHub, jane@example.com, 1 of 5"), or that nothing matches.
    private var highlightedSummary: String? {
        guard !showsUnlock else { return nil } // the keyboard is in the password field; it speaks for itself
        let list = entries
        guard !list.isEmpty else { return model.isUnlocked ? String(localized: "No results") : nil }
        let i = min(max(index, 0), list.count - 1)
        return String(localized: "\(spokenLabel(list[i])), \(i + 1) of \(list.count)")
    }

    /// Says the highlighted result now (after ↑ / ↓, opening or closing an item's actions). The keyboard stays in the
    /// search field the whole time, like Spotlight or Alfred, so this is how VoiceOver hears which result is chosen.
    private func announceHighlighted(lead: String? = nil, priority: NSAccessibilityPriorityLevel = .high) {
        pendingAnnouncement?.cancel(); pendingAnnouncement = nil
        guard NSWorkspace.shared.isVoiceOverEnabled, let summary = highlightedSummary else { return }
        Self.speak(lead.map { "\($0). \(summary)" } ?? summary, priority: priority)
    }

    /// Says the first result once typing pauses, so VoiceOver's echo of each letter isn't talked over.
    private func announceSoon(after delay: Duration = .milliseconds(450), priority: NSAccessibilityPriorityLevel = .medium) {
        pendingAnnouncement?.cancel(); pendingAnnouncement = nil
        guard NSWorkspace.shared.isVoiceOverEnabled else { return }
        let opening = model.quickSearchNonce
        pendingAnnouncement = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, model.quickSearchNonce == opening, model.quickSearchDismissNonce != opening else { return }
            announceHighlighted(priority: priority)
        }
    }

    /// VoiceOver pressed a row: highlight it, keep the panel open, and say so.
    private func highlight(_ i: Int) {
        guard entries.indices.contains(i) else { return }
        index = i
        rememberChoice()
        focused = !showsUnlock
        announceHighlighted()
    }

    /// A row's VoiceOver actions: everything the keys can do with it.
    @ViewBuilder private func rowActions(_ entry: Entry) -> some View {
        switch entry {
        case .item(let item):
            // Reversed: VoiceOver's actions menu lists them last first, and Fill and Copy belong at its top, with
            // Move to Trash… at the bottom, as in the actions list (→).
            ForEach(itemActions(item).reversed()) { action in
                Button(action.title) { action.run() }
            }
        case .command(let command):
            Button("Run") {
                if actionsFor == nil { close() }
                command.run()
            }
        case .generated:
            if let i = entries.firstIndex(where: { if case .generated = $0 { true } else { false } }) {
                Button("Copy") { index = i; run([]) }
                Button("Save as login") { index = i; run(.command) }
            }
        case .tool(let result):
            if let i = entries.firstIndex(where: { $0.id == entry.id }) {
                Button(result.returnTitle ?? String(localized: "Run")) { index = i; run([]) }
                if let alternate = result.alternate {
                    Button(alternate.title) { index = i; run(.option) }
                }
            }
        case .ssh(let choice):
            Button(choice.title) { choice.run() }
        }
    }

    /// Spoken from the palette's own panel, which has the keyboard even while another app is in front.
    private static func speak(_ text: String, priority: NSAccessibilityPriorityLevel) {
        let panel = NSApp.windows.first { $0 is QuickSearchPanel && $0.isVisible }
        NSAccessibility.post(element: panel ?? NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: priority.rawValue])
    }

    // MARK: Running

    /// ⌃⌘C / ⌥⌘C / ⌘C / ⌃⌘N on the highlighted row (#88): username, password, code, notes.
    /// The key is always taken: left to AppKit it reaches the Item menu and copies the *window's* selection, which is
    /// not what the palette is showing. A row with nothing of that kind copies nothing, like the menu's disabled
    /// command.
    private func copyHighlighted(_ target: PaletteCopyMonitor.Target) {
        // An item's actions are open: they are all about that item, whichever row is highlighted.
        let item: VaultItem
        if let actionsFor { item = actionsFor }
        else if case .item(let highlighted)? = highlightedEntry { item = highlighted }
        else { return }
        switch target {
        case .username:
            guard let username = item.username, !username.isEmpty, item.kind == .login else { return }
            let label = String(localized: "Username")
            finish(item, flash: String(localized: "\(label) copied")) { model.copy(username, label: label) }
        case .password:
            guard item.password?.isEmpty == false else { return }
            finish(item, flash: String(localized: "Password copied")) { model.copyPassword(item) }
        case .code:
            guard let totp = item.totp else { return }
            let label = String(localized: "Code")
            finish(item, flash: String(localized: "\(label) copied")) { model.copy(totp.code(), label: label) }
        case .notes:
            guard let notes = item.notes, !notes.isEmpty else { return }
            let label = String(localized: "Notes")
            finish(item, flash: String(localized: "\(label) copied")) { model.copy(notes, label: label) }
        }
    }

    private func run(_ modifiers: SwiftUI.EventModifiers) {
        guard let highlightedEntry, !waitsForTitle(highlightedEntry, modifiers) else { return }
        switch highlightedEntry {
        case .command(let command):
            // An item's action decides itself when to close (a copy lingers a moment to say so).
            if actionsFor == nil, !command.keepsOpen { close() }
            command.run()
        case .tool(let result):
            // ⌥↵: the row's second action. Already done and saying so: a second Return must not run the row again.
            let action = modifiers.contains(.option) ? result.alternate?.perform : result.perform
            guard let perform = action, flash == nil else { return }
            Task { @MainActor in
                switch await perform() {
                case .dismiss(let flash):
                    if let flash { flashThenClose(flash) } else { close() }
                case .keepOpen:
                    // As in nextsol: the tools are asked again, so a row that changed (a value drawn again) shows it.
                    await reaskTools()
                    focused = true
                case .setQuery(let text):
                    query = text
                    focused = true
                }
            }
        case .ssh(let choice):
            choice.run()
        case .generated:
            let value = generated
            guard !value.isEmpty else { return }
            if modifiers.contains(.command) {
                // ⌘↵: save it in a new login.
                close()
                model.bringToFront()
                model.beginEditing(EditRequest(mode: .create(.login), prefill: EditItemSheet.Prefill(password: value)))
            } else {
                finish(nil, flash: String(localized: "Password copied")) { model.copy(value, label: String(localized: "Password")) }
            }
        case .item(let item):
            // Called from another app: type into it, like KeePass's auto-type (↵ both, ⌃↵ username, ⌥↵ password,
            // ⌘↵ code; ⇧ also presses Return). Without Accessibility yet, the password is copied instead.
            if let context, item.kind == .login, item.username != nil || item.password != nil || item.totp != nil {
                fill(item, into: context, modifiers)
                return
            }
            // As everywhere in the palette: ⌃ the username, ⌥ the password, ⌘ the code.
            if modifiers.contains(.shift), let url = item.websiteURL {
                finish(item) { SSHLinkOpener.open(url) }
            } else if modifiers.contains(.control), item.kind == .login, let username = item.username, !username.isEmpty {
                let label = String(localized: "Username")
                finish(item, flash: String(localized: "\(label) copied")) { model.copy(username, label: label) }
            } else if modifiers.contains(.option), item.password != nil {
                finish(item, flash: String(localized: "Password copied")) { model.copyPassword(item) }
            } else if modifiers.contains(.command), let totp = item.totp {
                finish(item, flash: String(localized: "Code copied")) { model.copy(totp.code(), label: String(localized: "Code")) }
            } else {
                finish(item) { model.showItem(item.id) }
            }
        }
    }

    /// ⌘O: connects to the login's `ssh://` server. ↵ keeps typing its username and password. False when there is none.
    private func connect() -> Bool {
        // An item's actions are open: they are all about that item, whichever row is highlighted.
        let item: VaultItem
        if let actionsFor { item = actionsFor }
        else if case .item(let highlighted)? = highlightedEntry { item = highlighted }
        else { return false }
        guard item.kind == .login, let url = item.sshURL else { return false }
        finish(item) { SSHLinkOpener.open(url) }
        return true
    }

    /// Runs an item's action, then closes; a copy says so in the footer for a moment first. An item that asks for the
    /// master password first closes at once (the question comes up in the window). Without a copy, the palette closes
    /// before the action, so the keyboard is back where it was.
    private func finish(_ item: VaultItem?, flash label: String? = nil, _ work: @escaping () -> Void) {
        if let item { PaletteRecents.note(item.id) }
        if let item, !model.isRepromptPassed(item) {
            close()
            model.guarded(item, work)
            return
        }
        guard let label else {
            close()
            work()
            return
        }
        work()
        flashThenClose(label)
    }

    /// Says what was copied in the footer, then closes — unless the palette has been opened again meanwhile.
    private func flashThenClose(_ label: String) {
        flash = label
        Self.speak(label, priority: .high)
        let opening = model.quickSearchNonce
        Task {
            try? await Task.sleep(for: .milliseconds(550))
            if model.quickSearchNonce == opening { close() }
        }
    }

    /// ↵ pressed before the window's title arrived: what's on top may be about to change, so wait, then run the result
    /// that was highlighted. If another one is by then, do nothing: the user hasn't seen it yet.
    private func waitsForTitle(_ entry: Entry, _ modifiers: SwiftUI.EventModifiers) -> Bool {
        guard context?.titlePending == true, actionsFor == nil else { return false }
        if case .ssh = entry { return false } // a waiting request always comes first
        if case .tool = entry { return false } // a tool's answer doesn't depend on the window
        pendingReturn = (entry.id, modifiers)
        let opening = model.quickSearchNonce
        Task { @MainActor in
            await model.windowTitleRead?.value
            guard model.quickSearchNonce == opening, let pending = pendingReturn else { return }
            pendingReturn = nil
            // Still open, unlocked and holding the keyboard.
            guard model.quickSearchDismissNonce != opening, model.isUnlocked, NSApp.keyWindow != nil,
                  model.foreground?.titlePending == false else { return }
            keepChoice()
            guard highlightedEntry?.id == pending.entryID else { return }
            run(pending.modifiers)
        }
        return true
    }

    private func fill(_ item: VaultItem, into context: ForegroundContext, _ modifiers: SwiftUI.EventModifiers) {
        let submit = modifiers.contains(.shift)
        // Plain ↵ follows the window-title rule that matched. ⌃, ⌥ and ⌘ keep typing one part.
        let rule = modifiers.isDisjoint(with: [.control, .option, .command]) ? model.titleRule(for: item, in: context) : nil
        let steps: () -> [AutoType.Step] = {
            var steps: [AutoType.Step]
            if let rule {
                steps = rule.steps(value: item.autoTypeValue) ?? []
            } else if modifiers.contains(.control) {
                steps = item.username.map { [.text($0)] } ?? []
            } else if modifiers.contains(.option) {
                steps = item.password.map { [.text($0)] } ?? []
            } else if modifiers.contains(.command) {
                steps = item.totp.map { [.text($0.code())] } ?? []
            } else {
                steps = [item.username.map(AutoType.Step.text), item.username != nil && item.password != nil ? .tab : nil,
                         item.password.map(AutoType.Step.text)].compactMap { $0 }
            }
            if submit, !steps.isEmpty, steps.last != .enter { steps.append(.enter) }
            return steps
        }
        guard !steps().isEmpty else {
            if rule != nil { NSSound.beep() } // the row says what's missing
            return
        }
        PaletteRecents.note(item.id)
        close()
        model.guarded(item) {
            let fallback = modifiers.contains(.control) ? item.username.map { ($0, String(localized: "Username")) }
                : item.password.map { ($0, String(localized: "Password")) }
            model.autoType(steps(), into: context, fallback: fallback.map { (value: $0.0, label: $0.1) })
        }
    }

    /// Everything that can be done with one item, for its type: fill, copy each part, open, edit, favorite, trash.
    private func itemActions(_ item: VaultItem) -> [PaletteCommand] {
        var list: [PaletteCommand] = []
        func copy(_ id: String, _ title: String, _ symbol: String, shortcut: String? = nil, label: String, _ value: @escaping @MainActor () -> String) {
            list.append(PaletteCommand(id: id, title: title, symbol: symbol, shortcut: shortcut) {
                finish(item, flash: String(localized: "\(label) copied")) { model.copy(value(), label: label) }
            })
        }
        if item.kind == .login, let ssh = item.sshURL {
            list.append(PaletteCommand(id: "ssh", title: String(localized: "Connect with SSH"), symbol: "terminal", shortcut: "⌘O") {
                finish(item) { SSHLinkOpener.open(ssh) }
            })
        }
        if let context, item.kind == .login, item.username != nil || item.password != nil {
            let title = model.titleRule(for: item, in: context).map { String(localized: "Type \($0.keysText) into \(context.app)") }
                ?? String(localized: "Fill into \(context.app)")
            list.append(PaletteCommand(id: "fill", title: title, symbol: "keyboard", shortcut: "↵") {
                fill(item, into: context, [])
            })
            list.append(PaletteCommand(id: "fill-submit", title: String(localized: "Fill and Submit"), symbol: "return", shortcut: "⇧↵") {
                fill(item, into: context, .shift)
            })
        }
        if let username = item.username, !username.isEmpty, item.kind == .login {
            copy("username", String(localized: "Copy Username"), "person", shortcut: "⌃⌘C", label: String(localized: "Username")) { username }
        }
        if item.password?.isEmpty == false {
            list.append(PaletteCommand(id: "password", title: String(localized: "Copy Password"), symbol: "key", shortcut: "⌥⌘C") {
                finish(item, flash: String(localized: "Password copied")) { model.copyPassword(item) }
            })
        }
        if let totp = item.totp {
            copy("code", String(localized: "Copy One-Time Code"), "clock", shortcut: "⌘C", label: String(localized: "Code")) { totp.code() }
        }
        for field in item.fields.forDetailDisplay() {
            copy("field-" + field.id, String(localized: "Copy \(field.label)"), field.secret ? "lock" : "doc.on.doc", label: field.label) { field.value }
        }
        if let notes = item.notes, !notes.isEmpty {
            copy("notes", String(localized: "Copy Notes"), "note.text", shortcut: "⌃⌘N", label: String(localized: "Notes")) { notes }
        }
        if let url = item.websiteURL {
            if item.sshURL == nil {
                list.append(PaletteCommand(id: "open-site", title: String(localized: "Open Website"), symbol: "safari", shortcut: "⇧↵") {
                    finish(item) { NSWorkspace.shared.open(url) }
                })
            }
            list.append(PaletteCommand(id: "copy-site", title: String(localized: "Copy Website"), symbol: "link") {
                PaletteRecents.note(item.id)
                model.copyPlain(url.absoluteString)
                flashThenClose(String(localized: "Website copied"))
            })
        }
        if item.password?.isEmpty == false {
            list.append(PaletteCommand(id: "large-type", title: String(localized: "Show Password in Large Type"), symbol: "textformat.size") {
                PaletteRecents.note(item.id); close(); model.showLargeType(item)
            })
        }
        list.append(PaletteCommand(id: "show", title: String(localized: "Open in Vault"), symbol: "macwindow", shortcut: context == nil ? "↵" : nil) {
            finish(item) { model.showItem(item.id) }
        })
        guard item.isSupported else { return list }
        list.append(PaletteCommand(id: "edit", title: String(localized: "Edit"), symbol: "pencil") {
            PaletteRecents.note(item.id); close()
            model.bringToFront()
            model.guarded(item) { model.beginEditing(EditRequest(mode: .edit(item))) }
        })
        list.append(PaletteCommand(id: "favorite", title: item.favorite ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"),
                                   symbol: item.favorite ? "star.slash" : "star") {
            close(); Task { await model.toggleFavorite(item) }
        })
        list.append(PaletteCommand(id: "trash", title: String(localized: "Move to Trash…"), symbol: "trash") {
            close(); model.bringToFront(); model.confirmTrash(item)
        })
        return list
    }

    @MainActor
    static func commands(model: AppModel, close: @escaping () -> Void) -> [PaletteCommand] {
        func create(_ kind: AppModel.NewItemKind) { model.bringToFront(); model.beginEditing(EditRequest(mode: .create(kind))) }
        func go(_ section: SidebarSelection) { model.bringToFront(); model.requestedSection = section }
        var list: [PaletteCommand] = []
        if model.isUnlocked {
            list += [
                PaletteCommand(id: "new-login", title: String(localized: "New Login"), symbol: "key", shortcut: "⌘N",
                               keywords: ["add", "password", "create"]) { create(.login) },
                PaletteCommand(id: "new-note", title: String(localized: "New Secure Note"), symbol: "note.text", shortcut: "⇧⌘N",
                               keywords: ["add", "create"]) { create(.secureNote) },
                PaletteCommand(id: "new-api-key", title: String(localized: "New API Key"), symbol: "key.horizontal",
                               keywords: ["secret", "token", "provider", "add"]) { model.bringToFront(); model.beginAPIKey() },
                PaletteCommand(id: "tools-projects", title: String(localized: "Secrets"), symbol: "terminal",
                               keywords: ["apps", "projects", "tools", "api", "key", "secret", "profile", "agent"]) { go(.toolLaunches) },
                PaletteCommand(id: "install-tw", title: String(localized: "Install Terminal Helper"), symbol: "terminal",
                               keywords: ["tw", "cli", "command line", "path", "helper", "shell"]) { model.showHelperSetup() },
                PaletteCommand(id: "app-access", title: String(localized: "Access"), symbol: "checkmark.shield",
                               keywords: ["ssh", "permissions", "trust", "history", "revoke"]) { go(.access) },
                PaletteCommand(id: "new-card", title: String(localized: "New Card"), symbol: "creditcard", shortcut: "⌥⌘B",
                               keywords: ["add", "credit"]) { create(.card) },
                PaletteCommand(id: "new-identity", title: String(localized: "New Identity"), symbol: "person.crop.rectangle", shortcut: "⌥⌘I",
                               keywords: ["add", "address"]) { create(.identity) },
                PaletteCommand(id: "new-ssh", title: String(localized: "New SSH Key"), symbol: "terminal", shortcut: "⌥⌘K",
                               keywords: ["add", "ed25519"]) { create(.sshKey) },
                PaletteCommand(id: "new-bank-account", title: String(localized: "New Bank Account"), symbol: "building.columns",
                               keywords: ["add", "iban", "routing", "swift"]) { create(.bankAccount) },
                PaletteCommand(id: "new-drivers-license", title: String(localized: "New Driver's Licence"), symbol: "car",
                               keywords: ["add", "license", "driving", "id"]) { create(.driversLicense) },
                PaletteCommand(id: "new-passport", title: String(localized: "New Passport"), symbol: "globe.americas",
                               keywords: ["add", "travel", "id"]) { create(.passport) },
                PaletteCommand(id: "new-folder", title: String(localized: "New Folder…"), symbol: "folder.badge.plus", shortcut: "⌥⌘N") {
                    model.bringToFront(); model.promptNewFolder()
                },
                PaletteCommand(id: "new-send", title: String(localized: "New Send"), symbol: "paperplane", shortcut: "⌥⌘S",
                               keywords: ["share", "link"]) {
                    model.bringToFront(); model.composeNewSend()
                },
                PaletteCommand(id: "generator", title: String(localized: "Generator"), symbol: "dice", shortcut: "⌘G",
                               keywords: ["random", "generate", "password", "passphrase", "username"]) { model.bringToFront(); model.showingGenerator = true },
                PaletteCommand(id: "codes", title: String(localized: "One-Time Codes"), symbol: "clock.badge.checkmark",
                               keywords: ["totp", "2fa", "otp", "authenticator"]) { go(.codes) },
                PaletteCommand(id: "watchtower", title: String(localized: "Watchtower"), symbol: "checkmark.shield",
                               keywords: ["weak", "reused", "breach", "security"]) { go(.watchtower) },
                PaletteCommand(id: "sync", title: String(localized: "Sync Now"), symbol: "arrow.triangle.2.circlepath", keywords: ["refresh"]) {
                    Task { try? await model.refresh() }
                },
                PaletteCommand(id: "import", title: String(localized: "Import…"), symbol: "square.and.arrow.down", shortcut: "⇧⌘I",
                               keywords: ["csv", "json", "chrome", "safari", "firefox", "bitwarden"]) { model.beginImport() },
                PaletteCommand(id: "export", title: String(localized: "Export Vault…"), symbol: "square.and.arrow.up", shortcut: "⇧⌘E",
                               keywords: ["backup", "csv", "json"]) { model.beginExport() },
                PaletteCommand(id: "lock", title: String(localized: "Lock Vault"), symbol: "lock", shortcut: "⇧⌘L") { model.lock() },
            ]
            // Places in the vault: its sections, Send, and every folder.
            let places: [(VaultSection, String)] = [
                (.all, String(localized: "All Items")), (.favorites, String(localized: "Favorites")), (.logins, String(localized: "Logins")),
                (.passkeys, String(localized: "Passkeys")), (.cards, String(localized: "Cards")), (.identities, String(localized: "Identities")),
                (.documents, String(localized: "sidebar.documents")),
                (.notes, String(localized: "Secure Notes")), (.apiKeys, String(localized: "API Keys")), (.sshKeys, String(localized: "SSH Keys")), (.archive, String(localized: "Archive")),
                (.trash, String(localized: "Trash")),
            ]
            for (section, name) in places where model.showsNavigation(.section(section)) {
                list.append(PaletteCommand(id: "go-\(section)", title: String(localized: "Go to \(name)"), symbol: section.symbol,
                                           keywords: ["show", "open", "view"]) { go(.section(section)) })
            }
            list.append(PaletteCommand(id: "go-sends", title: String(localized: "Go to Send"), symbol: "paperplane", keywords: ["show", "open"]) { go(.sends) })
            for folder in model.folders {
                list.append(PaletteCommand(id: "go-folder-\(folder.id)", title: String(localized: "Go to folder \(folder.name)"), symbol: "folder",
                                           keywords: ["show", "open"]) { go(.folder(folder.name)) })
            }
            // Accounts: focus one, lock or unlock one, add another.
            if model.accounts.count > 1 {
                if model.accountFocus != nil {
                    list.append(PaletteCommand(id: "account-all", title: String(localized: "Show All Accounts"), symbol: "person.2",
                                               keywords: ["switch", "account"]) { model.bringToFront(); model.accountFocus = nil })
                }
                for account in model.accounts {
                    let open = model.isUnlocked(account.id)
                    if model.focusedAccountID != account.id {
                        list.append(PaletteCommand(id: "account-focus-\(account.id)", title: String(localized: "Switch to \(account.email)"),
                                                   symbol: "person.crop.circle", keywords: ["account", "show"]) {
                            model.bringToFront(); model.accountFocus = account.id
                        })
                    }
                    if open, model.sessions.count > 1 {
                        list.append(PaletteCommand(id: "account-lock-\(account.id)", title: String(localized: "Lock \(account.email)"),
                                                   symbol: "lock", keywords: ["account"]) { model.lock(account.id) })
                    } else if !open {
                        list.append(PaletteCommand(id: "account-unlock-\(account.id)", title: String(localized: "Unlock \(account.email)"),
                                                   symbol: "lock.open", keywords: ["account"]) {
                            model.bringToFront(); model.accountFocus = account.id
                        })
                    }
                }
            }
            list.append(PaletteCommand(id: "add-account", title: String(localized: "Add Account…"), symbol: "person.badge.plus",
                                       keywords: ["login", "sign in", "account"]) { model.bringToFront(); model.beginAddAccount() })
        }
        list.append(PaletteCommand(id: "clear-palette-history", title: String(localized: "Clear Palette History"),
                                   symbol: "clock.arrow.circlepath", keywords: ["history", "searches", "recent", "forget"]) {
            // The palette closes on this command: the vault's history skips that closing, Tools' isn't recorded then.
            model.paletteVaultHistory.clear()
            model.paletteToolsHistory.forget()
        })
        list.append(PaletteCommand(id: "help", title: String(localized: "Triwarden Help"), symbol: "questionmark.circle", shortcut: "⌘?",
                                   keywords: ["help", "guide", "docs"]) { model.showHelp() })
        list.append(PaletteCommand(id: "shortcuts", title: String(localized: "Keyboard Shortcuts"), symbol: "keyboard", shortcut: "⌃⇧/",
                                   keywords: ["keys", "help", "cheat sheet", "hotkeys"]) {
            model.showingShortcuts = true
        })
        list.append(PaletteCommand(id: "settings", title: String(localized: "Settings…"), symbol: "gearshape", shortcut: "⌘,",
                                   keywords: ["preferences", "options"]) {
            model.showSettings()
        })
        #if DEBUG
        list.append(PaletteCommand(id: "debug-notch", title: "Show Notch Status Demo", symbol: "rectangle.topthird.inset.filled",
                                   keywords: ["notch", "access", "trigger", "debug"]) { model.showNotchDemo() })
        #endif
        if model.showsAPIKeyTools, model.isUnlocked {
            list.append(PaletteCommand(id: "tools-guide", title: String(localized: "API Key Setup Guide"), symbol: "questionmark.circle",
                keywords: ["learn", "tools", "start", "tutorial"]) { model.showToolGuide() })
        }
        // Individual settings come after every action, so a shared word ("lock") still lists the action first.
        list += PaletteSettings.commands(model: model)
        return model.showsAPIKeyTools ? list : list.filter { !["new-api-key", "tools-projects", "install-tw", "go-apiKeys"].contains($0.id) }
    }
}

/// A scope typed into the query (`#Work`, `@me@example.com`, `card:`), shown as a chip; ✕ takes it out again.
private struct ScopeChip: View {
    let scope: PaletteQuery.Scope
    /// nil: a label only (the Tools chip), nothing to remove.
    var remove: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: scope.symbol).font(.system(size: 10, weight: .semibold))
            Text(verbatim: scope.label).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            if let remove {
                Button(action: remove) {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                }
                .buttonStyle(.plain)
                .help(Text("Remove"))
                .accessibilityLabel(Text("Remove \(scope.label)"))
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8).frame(height: 24)
        .frame(maxWidth: 180)
        .background(Color.primary.opacity(0.07), in: .capsule)
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// The vault is locked: unlock it here (master password, PIN or Touch ID) and the search goes on.
private struct PaletteUnlock: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Environment(\.windowVisible) private var windowVisible
    @State private var password = ""
    /// Bumped by the palette each time it opens over the locked vault (the row stays alive between openings).
    var focusRequest = 0
    /// Take the keyboard when the row appears in an open palette (it may have been gone, under a tool or after Esc,
    /// when the palette opened); false when it comes back while the user types in the search field.
    var autoFocus = true
    /// Esc in the password field; true when the palette took it (otherwise it goes on as before).
    var onEscape: () -> Bool = { false }
    @State private var usePassword = false
    /// Asks the password field to take the keyboard. A plain flag, because a FocusState that no view is
    /// attached to with `.focused(_:)` ignores every write, so the request never reached the field.
    @State private var focused = false

    private var hasPIN: Bool { model.unlockTarget.map { model.isPINEnabled($0.id) } ?? false }
    private var pinMode: Bool { hasPIN && !usePassword }

    var body: some View {
        if let account = model.unlockTarget {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    accountPicker(account)
                    Spacer()
                    if model.touchIDEnabled {
                        // In place, as on the window's door: no separate system dialog.
                        // Opening the palette over the locked vault asks for Touch ID straight away.
                        InPlaceTouchID(iconSize: 12, autoStart: autoFocus ? focusRequest : 0, active: windowVisible) { icon, start in
                            Button(action: start) {
                                HStack(spacing: 2) {
                                    icon
                                    Text(model.quickUnlock.name)
                                }
                                .font(.system(size: 12, weight: .medium))
                                .padding(.leading, 5).padding(.trailing, 10).frame(height: 28)
                                .background(Color.primary.opacity(0.07), in: .capsule)
                                .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("Unlock with \(model.quickUnlock.name)"))
                        }
                    }
                }
                UnlockCapsuleField(pinMode: pinMode, password: $password, focused: $focused, submit: submit)
                    .onKeyPress(.escape) {
                        guard onEscape() else { return .ignored }
                        focused = false
                        return .handled
                    }
                HStack(spacing: 8) {
                    if let message = model.errorMessage {
                        Text(verbatim: message)
                            .foregroundStyle(scheme == .dark ? Color(red: 1, green: 0.55, blue: 0.55) : Color(red: 0.8, green: 0.2, blue: 0.2))
                    } else if model.isBusy {
                        Text("Unlocking…").foregroundStyle(.secondary)
                    } else {
                        UnlockReturnHint(hasInput: !password.isEmpty)
                    }
                    Spacer()
                    if hasPIN {
                        Button(pinMode ? "Use master password" : "Use PIN") {
                            usePassword.toggle(); password = ""; model.errorMessage = nil; takeFocus()
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            }
            .padding(12)
            // Don't focus while the panel is still ordered out (prepare() prebuilds this view).
            // Focusing the SecureField then makes AppKit order the hidden panel front.
            .onChange(of: windowVisible) { _, visible in
                if visible { takeFocus() } else { focused = false }
            }
            .onChange(of: account.id) { resetForAccountChange() }
            .onChange(of: focusRequest) { Task { @MainActor in takeFocus() } }
            .onAppear { if autoFocus, focusRequest > 0, windowVisible { Task { @MainActor in takeFocus() } } }
            // Let go on close, so the next opening's request lands as a change.
            .onChange(of: model.quickSearchDismissNonce) { _, dismissed in
                if dismissed == model.quickSearchNonce { focused = false }
            }
            .onChange(of: model.errorMessage) { _, message in
                guard message != nil else { return }
                password = ""
                Task { @MainActor in takeFocus() }
            }
        } else {
            HStack {
                Label("Sign in to Triwarden to search your vault", systemImage: "person.crop.circle.badge.questionmark")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                Spacer()
                Button("Open Triwarden") { model.bringToFront() }
            }
            .padding(12)
        }
    }

    @ViewBuilder private func accountPicker(_ account: SavedAccount) -> some View {
        if model.accounts.count > 1 {
            Menu {
                ForEach(model.accounts, id: \.id) { candidate in
                    Button { select(candidate) } label: {
                        Label {
                            Text(verbatim: "\(candidate.email) · \(candidate.serverSummary)")
                        } icon: {
                            Image(systemName: candidate.id == account.id ? "checkmark" : "person.crop.circle")
                        }
                    }
                }
            } label: {
                accountLabel(account, showsPicker: true)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help(Text("Switch account"))
        } else {
            accountLabel(account, showsPicker: false)
        }
    }

    private func accountLabel(_ account: SavedAccount, showsPicker: Bool) -> some View {
        HStack(spacing: 10) {
            AccountAvatar(account: account, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("Unlock to search").font(.system(size: 13, weight: .semibold))
                Text(verbatim: "\(account.email) · \(account.serverSummary)")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if showsPicker {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func select(_ account: SavedAccount) {
        guard model.unlockTargetID != account.id else { return }
        model.unlockTargetID = account.id
        resetForAccountChange()
    }

    /// Focus the unlock field only while the palette window is actually on screen.
    /// `windowVisible` can lag one main-loop turn behind AppKit after `show()`; also
    /// accept a QuickSearchPanel that is already `isVisible`.
    private func takeFocus() {
        let panelVisible = NSApp.windows.contains { $0 is QuickSearchPanel && $0.isVisible }
        guard windowVisible || panelVisible else { return }
        focused = true
    }

    private func resetForAccountChange() {
        password = ""
        usePassword = false
        model.errorMessage = nil
        takeFocus()
    }

    private func submit() {
        guard !password.isEmpty, !model.isBusy else { return }
        let typed = password
        Task { if pinMode { await model.unlockWithPIN(typed) } else { await model.unlock(password: typed) } }
    }
}

/// `gen 24`, `passphrase`: the value itself, ready to copy (or to save in a new login).
/// A palette tool's row: its symbol, title and a one-line subtitle (a preview of the result). A row without an
/// action only informs, so it is dimmed.
/// Tools' notes under the field: how to write what is typed and what it takes. Text only, nothing to pick.
private struct ToolNotes: View {
    let notes: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(notes, id: \.self) { note in
                Label {
                    Text(verbatim: note).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "info.circle")
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

private struct ToolLine: View {
    let result: ToolResult
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            if let path = result.filePath {
                FileIcon(path: path, size: 28).frame(width: 32)
            } else if let color = result.color {
                // A swatch with a thin edge, so white and black still show on any row.
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha))
                    .overlay {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.primary.opacity(0.25), lineWidth: 1)
                    }
                    .frame(width: 22, height: 22).frame(width: 32)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: result.symbol).font(.system(size: 14)).foregroundStyle(selected ? Color.primary : .secondary).frame(width: 32)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: result.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                if let subtitle = result.subtitle {
                    Text(verbatim: subtitle).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .opacity(result.perform == nil ? 0.6 : 1)
        .modifier(RowHighlight(selected: selected && result.perform != nil))
    }
}

private struct GeneratedLine: View {
    let request: PaletteGenerate
    let value: String
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "dice").font(.system(size: 14)).foregroundStyle(selected ? Color.primary : .secondary).frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: value).font(.system(size: 14, weight: .medium, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    .contentTransition(.numericText())
                Text(verbatim: request.title).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .modifier(RowHighlight(selected: selected))
        .animation(.snappy(duration: 0.2), value: value)
    }
}

/// Spotlight-style selection: a soft neutral wash, no border, no colour slab.
private struct RowHighlight: ViewModifier {
    let selected: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.background {
            if selected {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(scheme == .dark ? 0.10 : 0.06))
            }
        }
    }
}

/// A small keycap, used for shortcuts and the hint bar.
struct Keycap: View {
    let keys: String
    /// Orange: the key the held modifiers lead to.
    var lit = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(verbatim: keys)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .lineLimit(1).fixedSize()
            .foregroundStyle(lit ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 18)
            .background(lit ? Color.orange.opacity(scheme == .dark ? 0.22 : 0.16) : Color.primary.opacity(scheme == .dark ? 0.10 : 0.05),
                        in: .rect(cornerRadius: 5, style: .continuous))
    }
}

/// One way to answer a waiting SSH signature. The first row carries who asked and which key.
struct SSHPaletteChoice: Identifiable {
    let id: String
    let prompt: SSHPrompt
    let title: LocalizedStringKey
    /// `title` as plain text, for VoiceOver.
    let spokenTitle: String
    let symbol: String
    /// The asking app, the tool, and the key. Only the recommended choice shows them.
    let showsIdentity: Bool
    let run: () -> Void
}

/// The asking app on the first choice; the other choices stay short and line up under its name.
private struct SSHPaletteLine: View {
    let choice: SSHPaletteChoice
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            if choice.showsIdentity {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: choice.prompt.headline)
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                    Text("via \(choice.prompt.toolChain) · \(choice.prompt.keyName)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if choice.prompt.appPath == nil, let path = choice.prompt.path {
                        Text(verbatim: path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            } else {
                Image(systemName: choice.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Color.primary : .secondary)
                    .frame(width: 32, height: 32)
                Text(choice.title)
                    .font(.system(size: 14))
            }
            Spacer(minLength: 8)
            if choice.showsIdentity {
                Text(choice.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(selected ? Color.primary : .secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(Color.primary.opacity(0.08), in: .capsule)
            }
        }
        .padding(.horizontal, 10)
        .frame(minHeight: choice.showsIdentity ? 56 : 36)
        .modifier(RowHighlight(selected: selected))
    }

    @ViewBuilder private var icon: some View {
        if let path = choice.prompt.appPath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .frame(width: 32, height: 32)
        } else {
            Image(systemName: "terminal")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 32, height: 32)
                .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: 8, style: .continuous))
        }
    }
}

/// A login row; when highlighted it shows its live code (what the keys do is in the footer). With several accounts
/// open, the account's letters; a password Watchtower flags carries its tag.
private struct ItemLine: View {
    @Environment(AppModel.self) private var model
    let item: VaultItem
    let selected: Bool
    /// The typed text, marked in the name and username.
    var highlight = ""

    /// Why the login's window-title rule can't be used here.
    private var ruleProblem: String? {
        guard let context = model.foreground, context.title != nil else { return nil }
        if let problem = AutoTypeRule.problem(in: item.autoTypeRules) {
            return String(localized: "Auto-type rule: \(problem.message)")
        }
        if let rule = model.titleRule(for: item, in: context), rule.steps(value: item.autoTypeValue) == nil {
            return String(localized: "Auto-type rule: this login is missing a value to type, or it contains a line break")
        }
        return nil
    }

    var body: some View {
        // The code and its ring sit at the row's centre, beside both the name and the hints below it.
        HStack(alignment: .center, spacing: 12) {
            // Icon, text and code all centre on the whole row (hints included).
            ItemIcon(item: item, size: 32)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(Highlight.marked(item.name, highlight)).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        AccountTag(accountId: item.accountId)
                        if let issue = item.passwordIssue(breaches: model.breachCounts), issue != .insecure {
                            HStack(spacing: 3) {
                                Image(systemName: issue.rowSymbol).font(.system(size: 8, weight: .bold))
                                Text(issue.shortLabel).font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(issue.tint)
                            .padding(.horizontal, 5).frame(height: 16)
                            .background(issue.tint.opacity(0.14), in: .capsule)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text(issue.rowLabel))
                        }
                    }
                    Text(Highlight.marked(item.username ?? item.host ?? "", highlight))
                        .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    if let ruleProblem {
                        Text(verbatim: ruleProblem).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2)
                    }
                }
            }
            Spacer(minLength: 8)
            if selected, let totp = item.totp {
                HStack(spacing: 12) { // on the app's shared clock
                    LiveOTPCode(totp: totp, size: 17)
                    LiveCountdownRing(totp: totp, size: 30)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .modifier(RowHighlight(selected: selected))
    }
}

private struct CommandLine: View {
    let command: PaletteCommand
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: command.symbol)
                .font(.system(size: 14))
                .foregroundStyle(selected ? Color.primary : .secondary)
                .frame(width: 32)
            Text(command.title).font(.system(size: 14)).lineLimit(1)
            Spacer(minLength: 8)
            if let detail = command.detail {
                Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            if let shortcut = command.shortcut { Keycap(keys: shortcut) }
        }
        .padding(.horizontal, 10).frame(height: 36)
        .modifier(RowHighlight(selected: selected))
    }
}

/// Where the palette was called from: the app's icon, and the page's site once the browser has said.
private struct ContextChip: View {
    let context: ForegroundContext

    var body: some View {
        HStack(spacing: 6) {
            if let icon = NSRunningApplication(processIdentifier: context.pid)?.icon {
                Image(nsImage: icon).resizable().frame(width: 16, height: 16)
            }
            Text(verbatim: context.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 10).frame(height: 26)
        .background(Color.primary.opacity(0.06), in: .capsule)
        .animation(.snappy(duration: 0.2), value: context.host)
        .help(Text(verbatim: context.host.map { "\(context.app) · \($0)" } ?? context.app))
    }
}
