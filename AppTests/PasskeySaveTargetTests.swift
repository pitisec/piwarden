import XCTest

final class PasskeySaveTargetTests: XCTestCase {
    private func login(_ id: String, user: String?, passkey: Bool = false, password: String? = "pw") -> VaultItem {
        VaultItem(id: id, name: "Amazon", username: user, host: nil, password: password, totp: nil, notes: nil,
                  uris: ["https://www.amazon.com"], favorite: false, hasPasskey: passkey)
    }

    // Issue #294: the sheet started on "New login", so a passkey for a site you had a login for landed in a new item.
    func testPicksTheOnlyLoginForTheSite() {
        XCTAssertEqual(PasskeySaveTarget.suggested(userName: "me@example.com", among: [login("a", user: "me@example.com")]), "a")
        XCTAssertEqual(PasskeySaveTarget.suggested(userName: "+1 555 0100", among: [login("a", user: "me@example.com")]), "a")
        XCTAssertEqual(PasskeySaveTarget.suggested(userName: "", among: [login("a", user: nil)]), "a")
    }

    func testPicksTheLoginWithTheSameUsername() {
        let items = [login("a", user: "kid@example.com"), login("b", user: "Me@Example.com")]
        XCTAssertEqual(PasskeySaveTarget.suggested(userName: "me@example.com", among: items), "b")
    }

    func testNewLoginWhenItIsSomeoneElsesAccount() {
        XCTAssertNil(PasskeySaveTarget.suggested(userName: "new@example.com", among: [login("a", user: "me@example.com")]))
    }

    func testNewLoginWhenSeveralAndNoneMatch() {
        let items = [login("a", user: "kid@example.com"), login("b", user: "me@example.com")]
        XCTAssertNil(PasskeySaveTarget.suggested(userName: "+1 555 0100", among: items))
    }

    func testNeverReplacesAPasskeyForYou() {
        XCTAssertNil(PasskeySaveTarget.suggested(userName: "me@example.com", among: [login("a", user: "me@example.com", passkey: true)]))
        XCTAssertNil(PasskeySaveTarget.suggested(userName: "", among: []))
    }

    // Automatic upgrade (conditional create, no sheet): only the one login with exactly the site's account name.
    func testAutomaticUpgradePicksTheLoginWithTheSameUsername() {
        let items = [login("a", user: "kid@example.com"), login("b", user: "Me@Example.com ")]
        XCTAssertEqual(PasskeySaveTarget.automatic(userName: "me@example.com", among: items)?.id, "b")
    }

    func testAutomaticUpgradeNeverGuesses() {
        // The only login, but another name: the sheet would offer it, the automatic upgrade does not.
        XCTAssertNil(PasskeySaveTarget.automatic(userName: "+1 555 0100", among: [login("a", user: "me@example.com")]))
        XCTAssertNil(PasskeySaveTarget.automatic(userName: "", among: [login("a", user: nil)]))
        // Two logins with that name: no way to tell which.
        XCTAssertNil(PasskeySaveTarget.automatic(userName: "me@example.com",
                                                 among: [login("a", user: "me@example.com"), login("b", user: "me@example.com")]))
    }

    func testAutomaticUpgradeNeedsAPasswordAndNoPasskey() {
        XCTAssertNil(PasskeySaveTarget.automatic(userName: "me@example.com", among: [login("a", user: "me@example.com", passkey: true)]))
        XCTAssertNil(PasskeySaveTarget.automatic(userName: "me@example.com", among: [login("a", user: "me@example.com", password: nil)]))
        XCTAssertNil(PasskeySaveTarget.automatic(userName: "me@example.com", among: [login("a", user: "me@example.com", password: "")]))
    }
}
