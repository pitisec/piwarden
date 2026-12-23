import SwiftUI

/// The window's backdrop, after the Liquid design: a soft wash of five glows (top-left, top-right, bottom-right,
/// bottom-left and a tail through the middle) under translucent panels. Dark mode keeps the same glows, faint, on deep
/// navy. Which colours the glows take is chosen in Settings › General › Glow color (`BackdropTheme`).
struct WindowBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Pref.backdrop) private var theme = BackdropTheme.pastel
    @Environment(\.reduceTransparency) private var reduceTransparency

    var body: some View {
        let dark = scheme == .dark
        let glows = theme.glows
        Group {
            if reduceTransparency {
                dark ? Color(red: 0.10, green: 0.105, blue: 0.125) : Color(red: 0.955, green: 0.957, blue: 0.972)
            } else {
                ZStack {
                    (dark ? Color(red: 0.07, green: 0.08, blue: 0.13) : Color(red: 0.95, green: 0.95, blue: 0.98))
                    if theme != .none {
                        glow(glows[0], at: UnitPoint(x: 0.08, y: 0.10), strength: dark ? 0.10 : 0.38)
                        glow(glows[1], at: UnitPoint(x: 0.92, y: 0.04), strength: dark ? 0.06 : 0.32)
                        glow(glows[2], at: UnitPoint(x: 0.74, y: 0.98), strength: dark ? 0.10 : 0.34)
                        glow(glows[3], at: UnitPoint(x: 0.22, y: 0.92), strength: dark ? 0.14 : 0.34)
                        glow(glows[4], at: UnitPoint(x: 0.55, y: 0.40), strength: dark ? 0.06 : 0.45) // the tail
                    }
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, at center: UnitPoint, strength: Double) -> some View {
        GeometryReader { geo in
            let radius = max(geo.size.width, geo.size.height) * 0.55
            RadialGradient(colors: [color.opacity(strength), color.opacity(0)], center: center, startRadius: 0, endRadius: radius)
        }
    }
}

/// The colours of the window's backdrop glows. `pastel` is the original wash; the others keep its layout and
/// strengths and change only the hues, so text and panels read the same on every one.
enum BackdropTheme: String, CaseIterable, Identifiable {
    case pastel, lavender, ocean, mint, sunset, rose, graphite
    /// No glows: the plain base colour only.
    case none

    var id: String { rawValue }

    var name: LocalizedStringResource {
        switch self {
        case .pastel: "Pastel"
        case .lavender: "Lavender"
        case .ocean: "Ocean"
        case .mint: "Mint"
        case .sunset: "Sunset"
        case .rose: "Rose"
        case .graphite: "Graphite"
        case .none: "None"
        }
    }

    /// Top-left, top-right, bottom-right, bottom-left, tail.
    var glows: [Color] {
        switch self {
        case .pastel:
            [rgb(0.97, 0.72, 0.79), rgb(1.00, 0.84, 0.60), rgb(0.56, 0.84, 0.78), rgb(0.73, 0.65, 0.95), rgb(0.80, 0.89, 0.96)]
        case .lavender:
            [rgb(0.82, 0.70, 0.96), rgb(0.90, 0.78, 0.98), rgb(0.66, 0.68, 0.96), rgb(0.73, 0.65, 0.95), rgb(0.86, 0.84, 0.98)]
        case .ocean:
            [rgb(0.60, 0.80, 0.98), rgb(0.62, 0.90, 0.96), rgb(0.48, 0.74, 0.92), rgb(0.58, 0.68, 0.96), rgb(0.80, 0.90, 0.98)]
        case .mint:
            [rgb(0.62, 0.90, 0.80), rgb(0.80, 0.94, 0.70), rgb(0.50, 0.84, 0.76), rgb(0.60, 0.86, 0.90), rgb(0.84, 0.95, 0.90)]
        case .sunset:
            [rgb(1.00, 0.74, 0.62), rgb(1.00, 0.86, 0.58), rgb(0.98, 0.66, 0.60), rgb(0.96, 0.70, 0.78), rgb(1.00, 0.90, 0.82)]
        case .rose:
            [rgb(0.98, 0.70, 0.80), rgb(0.99, 0.80, 0.86), rgb(0.94, 0.68, 0.86), rgb(0.88, 0.70, 0.94), rgb(0.98, 0.88, 0.92)]
        case .graphite:
            [rgb(0.80, 0.81, 0.85), rgb(0.85, 0.86, 0.89), rgb(0.76, 0.78, 0.82), rgb(0.78, 0.79, 0.84), rgb(0.88, 0.89, 0.92)]
        case .none:
            Array(repeating: rgb(0.95, 0.95, 0.98), count: 5) // the base colour: a plain swatch
        }
    }

    private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
}
