import AppKit
import SwiftUI

/// The lock screen's background: the desktop behind the window, blurred (an AppKit behind-window effect), with a light
/// wash so the field reads on any wallpaper. Nothing of the vault shows through: its contents are cleared on lock.
struct LockBackdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            BehindWindowBlur()
            // The wash takes the clicks the controls on top don't, so none reach the vault underneath, and drags the
            // window from them: the window has no title bar and moves from its toolbar strip, which this covers.
            (scheme == .dark ? Color.black.opacity(0.28) : Color.white.opacity(0.22))
                .contentShape(.rect)
                .gesture(WindowDragGesture())
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// `NSVisualEffectView` blending with what's behind the window: SwiftUI's materials only blur the window's own content.
private struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = ClickThroughEffectView()
        view.blendingMode = .behindWindow
        view.material = .fullScreenUI
        view.state = .active // stays blurred when the window isn't key
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Only draws: as an AppKit view it would otherwise win the hit test over the SwiftUI controls on top of it.
private final class ClickThroughEffectView: NSVisualEffectView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
