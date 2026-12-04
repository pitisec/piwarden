import SwiftUI

/// The login screen's side panel: the brand, its promise and what it keeps.
struct LoginDoorStage: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let ink = dark ? Color.white : Color(red: 0.05, green: 0.16, blue: 0.27)
        ZStack {
            // A panel like the app's own, on the window's base, edged by a hairline: two flat surfaces, nothing blending.
            Color.panel
                .overlay(alignment: .trailing) { Rectangle().fill(Color.primary.opacity(dark ? 0.08 : 0.06)).frame(width: 1) }
            // The welcome: the app's icon, its name and promise, and what it keeps — centred, quiet.
            VStack(alignment: .leading, spacing: 0) {
                Image(nsImage: BrandIcon.image)
                    .resizable().interpolation(.high)
                    .frame(width: 96, height: 96)
                    .shadow(color: .black.opacity(dark ? 0.45 : 0.18), radius: 18, y: 10)
                    .padding(.bottom, 22)
                Text(verbatim: "Triwarden")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(ink.opacity(0.6))
                    .padding(.bottom, 6)
                Text("Every login,\nbehind one door.")
                    .font(.system(size: 30, weight: .bold)).tracking(-0.6)
                    .foregroundStyle(ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 26)
                VStack(alignment: .leading, spacing: 14) {
                    feature("key.horizontal", "Passwords and passkeys, filled in anywhere")
                    feature("clock.badge.checkmark", "One-time codes, one click away")
                    feature("terminal", "SSH keys that sign without leaving the vault")
                }
                .foregroundStyle(ink.opacity(0.7))
            }
            .frame(maxWidth: 340, alignment: .leading)
            .padding(.horizontal, 44)
        }

        .accessibilityElement(children: .combine)
    }

    private func feature(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                .frame(width: 30, height: 30)
                .background(Color.primary.opacity(0.07), in: .rect(cornerRadius: 8, style: .continuous))
            Text(text).font(.system(size: 13))
        }
    }
}
