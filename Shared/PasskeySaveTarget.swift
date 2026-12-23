import Foundation

/// Where a new passkey goes when you don't pick: the login you already have for the site, so saving one adds it to
/// that login instead of quietly making a second login beside it. Shared by the AutoFill extension and its tests.
enum PasskeySaveTarget {
    /// `candidates`: the account's logins for the site. Returns the login to preselect, or nil for a new login.
    ///
    /// The login whose username is the account name the site gave the passkey comes first. Otherwise the site's only
    /// login, unless it clearly belongs to someone else (both names are email addresses, and they differ). A login that
    /// already holds a passkey is never picked for you: Bitwarden keeps one per login, so saving would replace it.
    static func suggested(userName: String, among candidates: [VaultItem]) -> String? {
        let open = candidates.filter { !$0.hasPasskey }
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        func username(_ item: VaultItem) -> String { (item.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        if !name.isEmpty, let same = open.first(where: { username($0).caseInsensitiveCompare(name) == .orderedSame }) {
            return same.id
        }
        guard candidates.count == 1, let only = open.first else { return nil }
        let theirs = username(only)
        let different = theirs.contains("@") && name.contains("@") && theirs.caseInsensitiveCompare(name) != .orderedSame
        return different ? nil : only.id
    }

    /// An automatic upgrade (a site's conditional passkey create, no sheet): the one login with exactly the account
    /// name the site gave, a password and no passkey yet. Nil when there is none or more than one, so nothing is
    /// guessed without asking.
    static func automatic(userName: String, among candidates: [VaultItem]) -> VaultItem? {
        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let same = candidates.filter { item in
            (item.username ?? "").trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(name) == .orderedSame
        }
        guard same.count == 1, let only = same.first, !only.hasPasskey, only.password?.isEmpty == false else { return nil }
        return only
    }
}
