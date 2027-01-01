import AppKit
import LocalAuthentication
import LocalAuthenticationEmbeddedUI
import SwiftUI

/// Signed in, vault locked: the desktop shows through, blurred; the master password in the middle of the window (Touch ID
/// just under it), and at the bottom who is unlocking, above "Not you? Log out". Works offline.
struct UnlockView: View {
    @Environment(AppModel.self) private var model
    @State private var password = ""
    /// With a PIN set, the field asks for it; this switches to the master password instead.
    @State private var usePassword = false
    @State private var errorAt: Date?
    /// Touch ID cannot present until this specific unlock window is active and key.
    @State private var windowIsInteractive = false
    /// Set once the lock screen is on screen.
    @State private var unlockUIReady = false
    /// Asks the password field to take the keyboard. A plain flag, because a FocusState that no view is
    /// attached to with `.focused(_:)` ignores every write, so the request never reached the field.
    @State private var focused = false

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                LockBackdrop()

                // The field in the middle of the window.
                DoorCore(password: $password, focused: $focused, pinMode: pinMode, hasPIN: hasPIN,
                         accountDoor: model.accountDoor != nil,
                         touchIDReady: unlockUIReady && windowIsInteractive,
                         switchMode: { usePassword.toggle(); password = ""; model.errorMessage = nil; focused = true },
                         submit: submit)
                    .shake(on: errorAt)
                    .frame(width: 280)
                    .position(x: size.width / 2, y: size.height / 2)

                // Who is unlocking, and "Not you? Log out" under it, at the bottom of the window.
                VStack(spacing: 10) {
                    AccountLine()
                        .padding(.horizontal, 24)
                    logOutLine
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 20)

                // A pending request, along the top.
                banner
                    .padding(.horizontal, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, 44)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .background { UnlockWindowReadinessProbe { windowIsInteractive = $0 } }
        // An account's door (other accounts open behind it): Esc goes back to all of them.
        .background {
            if model.accountDoor != nil {
                Button("") { model.accountFocus = nil }.keyboardShortcut(.cancelAction).hidden()
            }
        }
        // Switched to another locked account from the pill: start clean.
        .onChange(of: model.accountDoor) { _, door in
            guard door != nil else { return }
            password = ""; usePassword = false; focused = true
        }
        .onAppear {
            focused = true
            unlockUIReady = true
        }
        .onDisappear { unlockUIReady = false }
        .onChange(of: model.errorMessage) { _, message in
            // A wrong password: the light warms to red and the tumblers rewind to an empty field.
            guard message != nil else { return }
            errorAt = .now
            password = ""
            // Next turn: clearing the field in the same frame steals focus again.
            Task { @MainActor in focused = true }
        }
        .onChange(of: model.isBusy) { _, busy in
            // Key derivation disables the field and drops first responder. Return it once that ends in failure.
            guard !busy, model.errorMessage != nil else { return }
            Task { @MainActor in focused = true }
        }
        .onChange(of: password) { _, typed in if !typed.isEmpty, model.errorMessage != nil { model.errorMessage = nil } }
    }

    /// Name the pending request and offer a way to refuse it.
    @ViewBuilder
    private var banner: some View {
        if let request = model.sshAgent?.unlockRequest {
            SSHUnlockBanner(request: request) { model.sshAgent?.cancelUnlockRequest() }
                .frame(maxWidth: 460)
                .transition(.opacity)
        } else if let pending = model.pendingCredentialExchange {
            HStack(spacing: 12) {
                Image(systemName: "square.and.arrow.down.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ready to import from \(pending.sourceName)")
                        .font(.system(size: 13, weight: .semibold))
                    Text(pending.preview.items.isEmpty
                         ? "Unlock your vault to see why these items can't be imported."
                         : "Unlock your vault to review \(pending.preview.items.count) items.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Cancel") { model.cancelPendingCredentialExchange() }
                    .buttonStyle(.appSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .adaptiveMaterial(.regularMaterial, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
            .frame(maxWidth: 460)
            .transition(.opacity)
        }
    }

    /// "Not you? Log out" (all accounts only) above the account pill.
    private var accountFooter: some View {
        VStack(spacing: 10) {
            logOutLine
            // Account pill.
            AccountLine()
                .padding(.horizontal, 24)
        }
    }

    /// "Not you? Log out" at the bottom of the window (all accounts only: one account's door goes back instead).
    @ViewBuilder
    private var logOutLine: some View {
        if model.accountDoor == nil {
            HStack(spacing: 4) {
                Text("Not you?").foregroundStyle(.secondary)
                Button("Log out") { model.confirmLogOut(model.unlockTarget?.id) }
                    .buttonStyle(.plain).foregroundStyle(.primary).underline()
            }
            .font(.system(size: 11))
        }
    }

    private var hasPIN: Bool { model.unlockTarget.map { model.isPINEnabled($0.id) } ?? false }
    private var pinMode: Bool { hasPIN && !usePassword }

    private func submit() {
        guard !password.isEmpty, !model.isBusy else { return }
        let typed = password
        Task { if pinMode { await model.unlockWithPIN(typed) } else { await model.unlock(password: typed) } }
    }
}

/// The lock screen's controls: the master password and what's happening.
private struct DoorCore: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @Binding var password: String
    var focused: Binding<Bool>
    /// Asking for the PIN rather than the master password.
    var pinMode = false
    var hasPIN = false
    /// One account's door over the open vault: the way out is back to all accounts, not logging out.
    var accountDoor = false
    var touchIDReady = false
    var switchMode: () -> Void = {}
    let submit: () -> Void

    var body: some View {
        let dark = scheme == .dark
        VStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)

            UnlockCapsuleField(pinMode: pinMode, password: $password, focused: focused, submit: submit)

            // Touch ID just under the field: an icon that names itself on hover, or while it prompts.
            if model.touchIDEnabled { InlineTouchID(ready: touchIDReady) }

            Group {
                if let message = model.errorMessage {
                    Text(message).foregroundStyle(dark ? Color(red: 1, green: 0.55, blue: 0.55) : Color(red: 0.8, green: 0.2, blue: 0.2))
                } else if model.isBusy {
                    Text("Turning the tumblers…").foregroundStyle(.secondary)
                } else {
                    UnlockReturnHint(hasInput: !password.isEmpty)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1).minimumScaleFactor(0.8)
            .contentTransition(.opacity)
            .animation(.easeOut(duration: 0.2), value: model.errorMessage)
            .animation(.easeOut(duration: 0.2), value: model.isBusy)

            if hasPIN || accountDoor {
                HStack(spacing: 4) {
                    if hasPIN {
                        Button(pinMode ? "Use master password" : "Use PIN", action: switchMode)
                            .buttonStyle(.plain).foregroundStyle(.primary).underline()
                        if accountDoor { Text(verbatim: "·").foregroundStyle(.tertiary) }
                    }
                    if accountDoor {
                        Button("Show all accounts") { model.accountFocus = nil }
                            .buttonStyle(.plain).foregroundStyle(.primary).underline()
                            .help(Text("Back to the open accounts (Esc)"))
                    }
                }
                .font(.system(size: 11))
                .padding(.top, -4)
            }
        }
    }
}

/// "Press return to unlock", once the field has something to submit. Empty, the line stays so the door doesn't jump.
struct UnlockReturnHint: View {
    var hasInput: Bool

    var body: some View {
        Text("Press ↵ to unlock")
            .foregroundStyle(.tertiary)
            .opacity(hasInput ? 1 : 0)
            .accessibilityLabel(Text("Press Return to unlock"))
            .accessibilityHidden(!hasInput)
            .animation(.easeOut(duration: 0.2), value: hasInput)
    }
}

/// The master password (or PIN) in a capsule with its unlock arrow: the door's hub and a locked account's pane.
struct UnlockCapsuleField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    var pinMode = false
    @Binding var password: String
    var focused: Binding<Bool>
    let submit: () -> Void

    var body: some View {
        let dark = scheme == .dark
        HStack(spacing: 4) {
            PasswordField(title: pinMode ? "PIN" : "Master password", text: $password, look: .plain,
                          prompt: pinMode ? "PIN" : "Master password",
                          isFocused: focused, onSubmit: submit, autofill: false)
                .font(.system(size: 13))
            Button(action: submit) {
                ZStack {
                    if model.isBusy {
                        ProgressView().controlSize(.mini).tint(.white)
                    } else {
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold))
                    }
                }
                .foregroundStyle(password.isEmpty ? Color.secondary : Color.white)
                .frame(width: 26, height: 26)
                .background(password.isEmpty ? Color.primary.opacity(0.08) : Color.brandButton, in: .circle)
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .disabled(password.isEmpty || model.isBusy)
            .help(Text("Unlock"))
            .accessibilityLabel(Text("Unlock"))
            .animation(.easeOut(duration: 0.15), value: password.isEmpty)
        }
        .padding(.leading, 14).padding(.trailing, 5)
        .frame(height: 36)
        .background(dark ? Color.black.opacity(0.35) : Color.white.opacity(0.9), in: .capsule)
        // The whole capsule takes the pointer: the unlock arrow while it's disabled (nothing typed yet) and the margins
        // around it would otherwise let a drag through to the Transparent lock's backdrop, which moves the window.
        .contentShape(.capsule)
        .overlay(Capsule().strokeBorder(focused.wrappedValue ? Color.primary.opacity(dark ? 0.35 : 0.3) : Color.primary.opacity(0.1),
                                        lineWidth: focused.wrappedValue ? 1.5 : 1))
        .animation(.easeOut(duration: 0.15), value: focused.wrappedValue)
    }
}

/// Whose vault this is, as a quiet pill that opens a menu: the other accounts on this Mac, and adding one.
private struct AccountLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Menu {
            if model.accounts.count > 1 {
                ForEach(model.accounts, id: \.id) { account in
                    Button {
                        if model.accountDoor != nil {
                            // Over the open vault: switch the focus (an open account just lifts the door).
                            model.accountFocus = account.id
                        } else {
                            model.unlockTargetID = account.id
                        }
                        model.errorMessage = nil
                    } label: {
                        if account.id == model.unlockTarget?.id {
                            Label { Text(verbatim: account.email) } icon: { Image(systemName: "checkmark") }
                        } else {
                            Text(verbatim: account.email)
                        }
                    }
                }
                Divider()
            }
            Button("Add Account…", systemImage: "person.badge.plus") {
                model.beginAddAccount(sameServerAs: model.unlockTarget)
            }
        } label: {
            label
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize(horizontal: false, vertical: true)
        .help(Text(model.accounts.count > 1 ? "Switch account" : "Add another account"))
    }

    private var label: some View {
        let account = model.unlockTarget
        let dark = scheme == .dark
        return HStack(spacing: 8) {
            if let account { AccountAvatar(account: account, size: 24) }
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: account?.email ?? "").font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                Text(verbatim: account?.serverSummary ?? "").font(.system(size: 10)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
        }
        .padding(.leading, 6).padding(.trailing, 14).padding(.vertical, 5)
        .background(dark ? Color.white.opacity(0.06) : Color.white.opacity(0.7), in: .capsule)
        .overlay(Capsule().strokeBorder(Color.primary.opacity(dark ? 0.1 : 0.08)))
        .contentShape(.capsule)
        .accessibilityElement(children: .combine)
    }
}

/// Embedded Touch ID prompt. Access requests target one account, the main door opens all enrolled accounts.
struct InlineTouchID: View {
    @Environment(AppModel.self) private var model
    var ready: Bool
    var access: AccessUnlockPrompt? = nil
    var compact = false
    /// Incrementing this triggers a manual attempt (for example pressing Return on an empty quick-unlock field).
    var trigger = 0
    /// Incrementing this signals that the app became active while a non-activating panel was open.
    var activationPulse = 0
    @State private var context = LAContext()
    @State private var coordinator = InlineTouchIDCoordinator()
    @State private var delayedRetryTask: Task<Void, Never>?
    @State private var hovering = false
    @State private var labelWidth: CGFloat = 0
    @FocusState private var isFocused: Bool

    @Environment(\.colorScheme) private var scheme

    /// Touch ID prompts inline in the sensor glyph. The Mac password (or Apple Watch) needs the system's own sheet:
    /// the embedded view can't take a password, so binding it there would wait forever.
    private var method: AccountStore.QuickUnlockMethod { access?.quickUnlock ?? model.quickUnlock }
    private var inline: Bool { method == .touchID }

    private func authenticate(_ context: LAContext) async -> AppModel.TouchIDUnlockResult {
        if let access { return await access.authenticate(context) }
        return await model.unlockWithTouchID(context: context)
    }

    var body: some View {
        let dark = scheme == .dark
        let prompting = coordinator.prompting
        let open = !compact && (access != nil || hovering || prompting || isFocused)
        Button(action: requestManualAttempt) {
            HStack(spacing: 0) {
                ZStack {
                    // The system glyph only draws during a prompt; show ours otherwise.
                    Image(systemName: method.symbol).font(.system(size: 17)).foregroundStyle(.secondary)
                        .opacity(prompting ? 0 : 1)
                    if inline { TouchIDGlyph(context: context).opacity(prompting ? 1 : 0) }
                }
                .frame(width: 24, height: 24)
                .padding(.leading, 8)

                Text("Use \(method.name) to unlock").font(.system(size: 12, weight: .semibold))
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidth = $0 }
                    .padding(.leading, 8).padding(.trailing, 10)
                    .opacity(open ? 1 : 0)
                    .frame(width: open ? labelWidth + 18 : 0, alignment: .leading)
                    .clipped()
            }
            .padding(.trailing, 8)
            .frame(height: 36, alignment: .leading)
            // Closed, it's just the glyph; hovering or focusing wraps it in the pill that names it.
            .background(open ? AnyShapeStyle(dark ? Color.white.opacity(0.06) : Color.white.opacity(0.7)) : AnyShapeStyle(.clear),
                        in: .capsule)
            .overlay(Capsule().strokeBorder(isFocused ? Color.accentColor : open ? Color.primary.opacity(dark ? 0.1 : 0.08) : .clear,
                                            lineWidth: isFocused ? 2 : 1))
            .clipShape(.capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .focused($isFocused)
        .focusEffectDisabled()
        .onHover { h in withAnimation(.snappy(duration: 0.28, extraBounce: 0)) { hovering = h } }
        .help(open ? Text("Try \(method.name) again") : Text("Use \(method.name) to unlock"))
        .accessibilityLabel(Text("Use \(method.name) to unlock"))
        .onChange(of: trigger) { _, _ in requestManualAttempt() }
        .onChange(of: activationPulse) { _, _ in
            delayedRetryTask?.cancel()
            coordinator.appActivated(isReady: ready)
        }
        .onChange(of: ready, initial: true) { _, isReady in
            delayedRetryTask?.cancel()
            if coordinator.readinessChanged(isReady: isReady, inline: inline) {
                context.invalidate()
            }
        }
        .onDisappear {
            delayedRetryTask?.cancel()
            if access != nil { context.invalidate() }
        }
        .task(id: coordinator.attempt) {
            guard coordinator.attempt > 0, ready else { return }
            delayedRetryTask?.cancel()
            let startedReadyCycle = withAnimation(.snappy(duration: 0.28, extraBounce: 0)) {
                coordinator.beginPrompt()
            }
            guard inline else {
                _ = await authenticate(LAContext())
                withAnimation(.snappy(duration: 0.28, extraBounce: 0)) {
                    _ = coordinator.finishPrompt(retryWhenInteractive: false, isReady: ready, startedReadyCycle: startedReadyCycle)
                }
                return
            }
            // A fresh context per attempt; the embedded view shows its prompt inline.
            let fresh = LAContext()
            context = fresh
            // Let the authentication view attach, become visible and bind this context before policy evaluation.
            do { try await Task.sleep(for: .milliseconds(150)) } catch {
                fresh.invalidate()
                _ = coordinator.finishPrompt(retryWhenInteractive: false, isReady: ready, startedReadyCycle: startedReadyCycle)
                return
            }
            guard ready else {
                fresh.invalidate()
                _ = coordinator.finishPrompt(retryWhenInteractive: false, isReady: ready, startedReadyCycle: startedReadyCycle)
                return
            }
            let result = await authenticate(fresh)
            let followUp = withAnimation(.snappy(duration: 0.28, extraBounce: 0)) {
                coordinator.finishPrompt(retryWhenInteractive: result == .retryWhenInteractive,
                                         isReady: ready, startedReadyCycle: startedReadyCycle)
            }
            if followUp == .retryAfterDelay {
                delayedRetryTask = Task { @MainActor in
                    do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
                    coordinator.performDelayedSoftRetry(isReady: ready)
                }
            }
        }
    }

    private func requestManualAttempt() {
        delayedRetryTask?.cancel()
        coordinator.requestManualAttempt(isReady: ready)
    }
}

/// Reports whether the SwiftUI unlock surface's own window can present an interactive authentication prompt.
struct UnlockWindowReadinessProbe: NSViewRepresentable {
    var needsActiveApp = true
    /// False for the notch: its panel may not stay key (another app keeps focus), and Touch ID still reads there.
    var needsKeyWindow = true
    var changed: (Bool) -> Void
    var appActivated: (() -> Void)? = nil

    func makeNSView(context: Context) -> ReadinessView {
        let view = ReadinessView()
        view.needsActiveApp = needsActiveApp
        view.needsKeyWindow = needsKeyWindow
        view.changed = changed
        view.appActivated = appActivated
        return view
    }

    func updateNSView(_ view: ReadinessView, context: Context) {
        view.changed = changed
        view.appActivated = appActivated
        view.reportSoon()
    }

    final class ReadinessView: NSView {
        var changed: ((Bool) -> Void)?
        var appActivated: (() -> Void)?
        var needsActiveApp = true
        var needsKeyWindow = true
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard let window else { reportSoon(); return }
            let center = NotificationCenter.default
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                         NSWindow.didChangeOcclusionStateNotification] {
                observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                })
            }
            for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
                let activated = name == NSApplication.didBecomeActiveNotification
                observers.append(center.addObserver(forName: name, object: NSApp, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.report()
                        if activated { self?.appActivated?() }
                    }
                })
            }
            reportSoon()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { stopObserving() }
            super.viewWillMove(toWindow: newWindow)
        }

        func reportSoon() { DispatchQueue.main.async { [weak self] in self?.report() } }

        private func report() {
            guard needsKeyWindow else { changed?(window?.isVisible == true); return }
            changed?(window?.isKeyWindow == true && (!needsActiveApp || NSApp.isActive))
        }

        private func stopObserving() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
        }
    }
}

/// Touch ID asked for in place, as on the vault window's door: while it asks, the system's own sensor glyph replaces the
/// fingerprint inside `content`, instead of the separate "wants to unlock" dialog. For the menu bar panel and the
/// palette; `content` gets the icon to show and the action that starts the prompt.
struct InPlaceTouchID<Content: View>: View {
    @Environment(AppModel.self) private var model
    var iconSize: CGFloat = 15
    /// Each change starts Touch ID on its own (the palette bumps it every time it opens over the locked vault).
    /// The Mac password is never started this way: its system sheet would cover the field the user may type in.
    var autoStart = 0
    /// False while the panel is hidden: a running prompt is cancelled, nobody can see it.
    var active = true
    @ViewBuilder let content: (_ icon: AnyView, _ start: @escaping () -> Void) -> Content
    @State private var context = LAContext()
    @State private var prompting = false
    /// An auto start asked for while the panel was still hidden; it runs once the panel shows.
    @State private var autoStartPending = false
    /// `active` as of now, for the attempt that is already running (a captured `active` would be stale).
    @State private var activeNow = true

    /// Touch ID prompts in place; the Mac password (or Apple Watch) needs the system's own sheet (upstream #301).
    private var inline: Bool { model.quickUnlock == .touchID }

    var body: some View {
        content(AnyView(icon), start)
            // Gone with its panel: nothing left to show the prompt in.
            .onDisappear { if prompting { context.invalidate() } }
            .onChange(of: autoStart) {
                autoStartPending = true; startOnItsOwn()
            }
            .onAppear {
                activeNow = active
                if autoStart > 0 { autoStartPending = true; startOnItsOwn() }
            }
            .onChange(of: active) { _, isActive in
                activeNow = isActive
                if isActive { startOnItsOwn() } else if prompting { context.invalidate() }
            }
    }

    private func startOnItsOwn() {
        guard autoStartPending, inline, active, !prompting else { return }
        autoStartPending = false
        start()
    }

    private var icon: some View {
        ZStack {
            Image(systemName: model.quickUnlock.symbol).font(.system(size: iconSize)).opacity(prompting && inline ? 0 : 1)
            if inline { TouchIDGlyph(context: context).opacity(prompting ? 1 : 0) }
        }
        .frame(width: 22, height: 22)
    }

    private func start() {
        guard !prompting, !model.isBusy else { return }
        guard inline else {
            prompting = true
            Task { await model.unlockWithTouchID(); prompting = false }
            return
        }
        prompting = true
        Task {
            // A panel that has only just come up may not take a prompt yet ("not interactive"): try again a few
            // times while it stays up, each with a fresh context bound to the embedded view before it's evaluated.
            for attempt in 0..<5 {
                let fresh = LAContext()
                context = fresh
                try? await Task.sleep(for: .milliseconds(attempt == 0 ? 150 : 300))
                guard activeNow else { break }
                let result = await model.unlockWithTouchID(context: fresh)
                guard result == .retryWhenInteractive, activeNow else { break }
            }
            prompting = false
        }
    }
}

private struct TouchIDGlyph: NSViewRepresentable {
    let context: LAContext

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        install(in: container)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        // LAAuthenticationView is bound to one LAContext; swap the child when it changes.
        if (container.subviews.first as? LAAuthenticationView)?.context !== self.context { install(in: container) }
    }

    private func install(in container: NSView) {
        container.subviews.forEach { $0.removeFromSuperview() }
        let glyph = LAAuthenticationView(context: self.context, controlSize: .small)
        glyph.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glyph)
        NSLayoutConstraint.activate([
            glyph.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
    }
}

/// A waiting signature also appears on the main door if the user opens it. Unlocking continues to the usual
/// approval; Cancel refuses the signature. Names only, never key material.
struct SSHUnlockBanner: View {
    let request: SSHUnlockRequest
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text("“\(request.displayName)” is waiting to sign with “\(request.keyName)”")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, Int(request.deadline.timeIntervalSince(context.date).rounded(.up)))
                    Group {
                        if request.waiting > 1 {
                            Text("Unlock to review \(request.waiting) signatures · \(left)s")
                        } else {
                            Text("Unlock to review it · via \(request.via) · \(left)s")
                        }
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button("Cancel", action: cancel)
                .controlSize(.small)
                .help(Text("Refuse this signature"))
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .adaptiveMaterial(.regularMaterial, in: .capsule)
        .overlay(Capsule().strokeBorder(.separator, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}
