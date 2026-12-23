import Foundation

/// A page's automatic passkey upgrade (WebAuthn conditional create) that reaches the app through the browser
/// extension: Chrome, Brave, Edge and Firefox send it to their own password manager, never to macOS AutoFill. These are
/// the checks the app makes before it adds a passkey to a login without showing anything.
enum BrowserPasskey {
    /// How long after Triwarden filled a login's password on a page that site may add a passkey to it.
    static let recentFill: TimeInterval = 5 * 60

    /// The relying party id a page on `host` may use: the host itself, or a parent domain of it with at least one dot
    /// (`example.com` for `login.example.com`, never `com`).
    static func rpIdAllowed(_ rpId: String, host: String) -> Bool {
        let rp = rpId.lowercased(), host = host.lowercased()
        guard !rp.isEmpty, !host.isEmpty, !rp.hasPrefix("."), !rp.hasSuffix(".") else { return false }
        if rp == host { return true }
        return rp.contains(".") && host.hasSuffix("." + rp)
    }

    /// The login the passkey goes to: the site's one login with the account name the page gave, a password and no
    /// passkey, filled by Triwarden in the last few minutes. Nil when any login for the site already holds one of the
    /// page's excluded credentials (the site knows that account has a passkey).
    static func target(userName: String, among logins: [VaultItem], excluded: [Data], filled: [String: Date],
                       now: Date = .now) -> VaultItem? {
        let excludedHit = logins.contains { item in item.passkeys.contains { $0.rawId.map(excluded.contains) ?? false } }
        guard !excludedHit, let item = PasskeySaveTarget.automatic(userName: userName, among: logins),
              let at = filled[item.id], at <= now, now.timeIntervalSince(at) <= recentFill else { return nil }
        return item
    }
}
