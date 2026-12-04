import Foundation
import Testing
@testable import PaletteTools

private let en = Locale(identifier: "en_US")
private let copied = ToolOutcome.dismiss(flash: "Copied")

@MainActor private func rows(_ text: String, prefix: String? = nil, clipboard: FakeClipboardText = FakeClipboardText(nil)) async -> [ToolResult] {
    await SubnetTool(access: clipboard, locale: en).results(for: ToolQuery(prefix: prefix, text: text)).rows
}

/// The package's strings in one language, as the app would read them with that language first.
private func hosts(_ count: Int, in language: String) throws -> String {
    let path = try #require(Bundle.module.path(forResource: language, ofType: "lproj"))
    let bundle = try #require(Bundle(path: path))
    let format = bundle.localizedString(forKey: "%lld hosts", value: nil, table: nil)
    return String(format: format, locale: Locale(identifier: language), Int64(count))
}

@MainActor
struct SubnetToolTests {
    @Test func identity() async {
        let t = SubnetTool(access: FakeClipboardText(nil))
        #expect(t.id == "subnet")
        #expect(t.prefixes.isEmpty && t.answersWithoutPrefix)
        #expect(t.symbol == "network")
        #expect(t.name == "Network Calculator")
        #expect(await t.results(for: ToolQuery(prefix: nil, text: "10.0.0.1/8")).title == "Network")
    }

    @Test func rowsWithShortLabels() async {
        let clipboard = FakeClipboardText(nil)
        let r = await rows("192.168.1.10/24", clipboard: clipboard)
        #expect(r.map(\.title) == [
            "net 192.168.1.0/24", "ips 192.168.1.1 – 192.168.1.254", "bc 192.168.1.255", "mask 255.255.255.0",
        ])
        #expect(r.map(\.subtitle) == ["192.168.1.10/24", "254 hosts", "broadcast", "wild 0.0.0.255"])
        #expect(r.map(\.id) == ["network", "hosts", "broadcast", "mask"])
        #expect(r.allSatisfy { $0.symbol == "network" && $0.returnTitle == "Copy" && $0.alternate == nil })
        for row in r { #expect(await row.perform?() == copied) }
        #expect(clipboard.written == ["192.168.1.0/24", "192.168.1.1-192.168.1.254", "192.168.1.255", "255.255.255.0"])
    }

    @Test func noBroadcastRowForPointToPointAndHosts() async {
        let p2p = await rows("10.0.0.1/31")
        #expect(p2p.map(\.title) == ["net 10.0.0.0/31", "ips 10.0.0.0 – 10.0.0.1", "mask 255.255.255.254"])
        #expect(p2p[1].subtitle == "2 hosts")
        #expect(await rows("10.0.0.7/32")[1].subtitle == "1 host")
        #expect(await rows("10.0.0.0/8")[1].subtitle == "16,777,214 hosts")
    }

    @Test func nothingUnderAPrefixOrForOtherText() async {
        #expect(await rows("192.168.1.10/24", prefix: "f").isEmpty)
        #expect(await rows("192.168.1.10").isEmpty)
        #expect(await rows("2+2").isEmpty)
    }

    @Test func polishHostCounts() throws {
        #expect(try [1, 2, 4, 5, 12, 14, 22, 25, 112, 254].map { try hosts($0, in: "pl") } == [
            "1 host", "2 hosty", "4 hosty", "5 hostów", "12 hostów", "14 hostów", "22 hosty", "25 hostów",
            "112 hostów", "254 hosty",
        ])
    }
}
