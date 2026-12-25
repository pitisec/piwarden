import XCTest

final class SSHCommandTests: XCTestCase {
    private func command(_ link: String) -> [String]? { SSHCommand.arguments(URL(string: link)!) }

    func testUserAndHost() {
        XCTAssertEqual(command("ssh://root@web-1.example.com"), ["ssh", "root@web-1.example.com"])
    }

    func testHostAlone() {
        XCTAssertEqual(command("ssh://192.168.1.10"), ["ssh", "192.168.1.10"])
    }

    func testPortGoesToDashP() {
        XCTAssertEqual(command("ssh://deploy@example.com:2222"), ["ssh", "-p", "2222", "deploy@example.com"])
    }

    func testAnOptionForAUserOrHostIsRefused() {
        XCTAssertNil(command("ssh://-oProxyCommand=x@example.com"))
    }
}
