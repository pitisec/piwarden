import Foundation
import Testing
@testable import PaletteTools

@Suite struct KeyCaseTests {
    @Test(arguments: [
        ("user_name", "userName"),
        ("__meta", "__meta"),
        ("ID_number", "idNumber"),
        ("_private_key", "_privateKey"),
        ("user_ID", "userId"),
        ("id", "id"),
        ("Name", "Name"),
        ("userName", "userName"),
        ("a__b", "aB"),
        ("trailing_", "trailing_"),
        ("first-name", "first-name"),
        ("user_firstName", "userFirstName"),
        ("user_HTMLParser", "userHTMLParser"),
        ("HTTP_status_code", "httpStatusCode"),
        ("item2_ID3", "item2Id3"),
        ("HTMLParser_id", "htmlParserId"),
        ("XMLHttp_request", "xmlHttpRequest"),
        ("Name_x", "nameX"),
        ("ID2_x", "id2X"),
        ("ID2X_y", "id2xY"),
    ])
    func camel(input: String, expected: String) {
        #expect(KeyCase.camel(input) == expected)
    }

    @Test(arguments: [
        ("userName", "user_name"),
        ("userID", "user_id"),
        ("HTMLParser", "html_parser"),
        ("item2Count", "item2_count"),
        ("id", "id"),
        ("ID", "ID"),
        ("Name", "Name"),
        ("_privateKey", "_private_key"),
        ("user_name", "user_name"),
        ("getHTTPResponseCode", "get_http_response_code"),
        ("first-name", "first-name"),
    ])
    func snake(input: String, expected: String) {
        #expect(KeyCase.snake(input) == expected)
    }

    private func style(_ text: String) throws -> KeyStyle {
        KeyCase.style(of: try #require(JSONDocument.parse(text)))
    }

    @Test func detectsStyle() throws {
        #expect(try style(#"{"user_name":1,"id":2,"meta":{"created_at":3}}"#) == .snake)
        #expect(try style(#"{"userName":1,"id":2,"list":[{"createdAt":3}]}"#) == .camel)
        #expect(try style(#"{"user_name":1,"userId":2}"#) == .unknown)
        #expect(try style(#"{"id":1,"name":2}"#) == .unknown)
        #expect(try style("[1,2]") == .unknown)
        #expect(try style(#"{"id":"user_name"}"#) == .unknown)
    }

    @Test func renamesKeysOnlyAndKeepsValues() throws {
        let value = try #require(JSONDocument.parse(
            #"{"user_name":"first_name","items":[{"item_count":1.0}],"id":"x","café_bar":2}"#
        ))
        let renamed = try #require(KeyCase.renamingKeys(value, using: KeyCase.camel))
        #expect(JSONDocument.compact(renamed)
            == #"{"userName":"first_name","items":[{"itemCount":1.0}],"id":"x","caféBar":2}"#)
    }

    @Test func unchangedKeysKeepRawForm() throws {
        let value = try #require(JSONDocument.parse(#"{"café":1,"a\"b":2}"#))
        let renamed = try #require(KeyCase.renamingKeys(value, using: KeyCase.camel))
        #expect(JSONDocument.compact(renamed) == #"{"café":1,"a\"b":2}"#)
    }

    @Test func collisionIsNil() throws {
        let value = try #require(JSONDocument.parse(#"{"a_b":1,"aB":2}"#))
        #expect(KeyCase.renamingKeys(value, using: KeyCase.camel) == nil)
        let nested = try #require(JSONDocument.parse(#"[{"x":{"user_id":1,"userId":2}}]"#))
        #expect(KeyCase.renamingKeys(nested, using: KeyCase.snake) == nil)
        let siblings = try #require(JSONDocument.parse(#"[{"a_b":1},{"aB":2}]"#))
        #expect(KeyCase.renamingKeys(siblings, using: KeyCase.camel) != nil)
    }
}
