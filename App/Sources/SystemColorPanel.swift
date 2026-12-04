import AppKit
import PaletteTools

/// Opens the shared system colour panel on a colour from the palette's Tools.
struct SystemColorPanel: ColorPanelOpening {
    @MainActor func open(_ color: ColorValue) {
        let panel = NSColorPanel.shared
        // The panel may be shared with a colour well elsewhere in the app. Closing it lets an active well let go,
        // also when the panel is only hidden (the app lost focus); without a target a change here sets nothing else.
        panel.close()
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.showsAlpha = true
        panel.color = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
        NSApp.activate()
        panel.orderFrontRegardless()
        panel.makeKey()
    }
}
