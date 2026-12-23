import TriCrypto
import XCTest

final class BrowserPasskeyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func login(_ id: String, user: String, passkeyId: String? = nil) -> VaultItem {
        var item = VaultItem(id: id, name: "Shop", username: user, host: nil, password: "pw", totp: nil, notes: nil,
                             uris: ["https://shop.example"], favorite: false, hasPasskey: passkeyId != nil)
        if let passkeyId {
            item.passkeys = [PasskeyCredential(credentialId: passkeyId, keyValue: "", rpId: "shop.example")]
        }
        return item
    }

    func testRpIdIsTheHostOrAParentDomain() {
        XCTAssertTrue(BrowserPasskey.rpIdAllowed("example.com", host: "example.com"))
        XCTAssertTrue(BrowserPasskey.rpIdAllowed("example.com", host: "login.Example.com"))
        XCTAssertTrue(BrowserPasskey.rpIdAllowed("localhost", host: "localhost"))
        XCTAssertFalse(BrowserPasskey.rpIdAllowed("com", host: "example.com"))
        XCTAssertFalse(BrowserPasskey.rpIdAllowed("other.com", host: "example.com"))
        XCTAssertFalse(BrowserPasskey.rpIdAllowed("ample.com", host: "example.com"))
        XCTAssertFalse(BrowserPasskey.rpIdAllowed("", host: "example.com"))
        XCTAssertFalse(BrowserPasskey.rpIdAllowed(".example.com", host: "a.example.com"))
    }

    func testTargetsTheLoginFilledAMomentAgo() {
        let items = [login("a", user: "me"), login("b", user: "kid")]
        let hit = BrowserPasskey.target(userName: "me", among: items, excluded: [], filled: ["a": now.addingTimeInterval(-60)], now: now)
        XCTAssertEqual(hit?.id, "a")
    }

    func testNothingWhenTheLoginWasNotFilledRecently() {
        let items = [login("a", user: "me")]
        XCTAssertNil(BrowserPasskey.target(userName: "me", among: items, excluded: [], filled: [:], now: now))
        XCTAssertNil(BrowserPasskey.target(userName: "me", among: items, excluded: [],
                                           filled: ["a": now.addingTimeInterval(-BrowserPasskey.recentFill - 1)], now: now))
        // Another login was filled: not this one.
        XCTAssertNil(BrowserPasskey.target(userName: "me", among: items + [login("b", user: "kid")], excluded: [],
                                           filled: ["b": now], now: now))
    }

    func testNothingWhenTheSiteExcludesAPasskeyWeHold() throws {
        let id = "a2f5f2d4-5e2b-4c1e-8f3a-0123456789ab"
        let raw = try XCTUnwrap(Passkey.rawCredentialID(id))
        let items = [login("a", user: "me"), login("b", user: "old", passkeyId: id)]
        XCTAssertNil(BrowserPasskey.target(userName: "me", among: items, excluded: [raw], filled: ["a": now], now: now))
        XCTAssertEqual(BrowserPasskey.target(userName: "me", among: items, excluded: [Data([9])], filled: ["a": now], now: now)?.id, "a")
    }
}
