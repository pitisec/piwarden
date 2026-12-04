import Foundation
import Testing
@testable import PaletteTools

struct SubnetTests {
    @Test func parsesCIDRAndDottedMasks() {
        let net = Subnet.parse("192.168.1.10/24")
        #expect(net?.prefixLength == 24)
        #expect(Subnet.parse("192.168.1.10 255.255.255.0") == net)
        #expect(Subnet.parse(" 192.168.1.10/255.255.255.0 ") == net)
        #expect(Subnet.parse("10.0.0.1/0")?.prefixLength == 0)
        #expect(Subnet.parse("10.0.0.1/32")?.prefixLength == 32)
        #expect(Subnet.parse("192.168.1.10  255.255.255.0") == net)
        #expect(Subnet.parse("192.168.1.10\t255.255.255.0") == net)
    }

    @Test func rejectsWhatIsNotAnAddressWithAMask() {
        for text in [
            "192.168.1.10", "192.168.1.256/24", "192.168.01.1/24", "192.168.1/24", "192.168.1.1/33",
            "192.168.1.1/-1", "192.168.1.1 255.0.255.0", "192.168.1.1/24/8", "a.b.c.d/24", "1.2.3.4/ 24",
            "1.2.3.4 /24", "", "2+2", "192.168.1.1 255.255.255.0 x", "10.0.0.1/08", "10.0.0.1/00",
        ] {
            #expect(Subnet.parse(text) == nil, "\(text)")
        }
    }

    @Test func computesTheNetwork() throws {
        let n = try #require(Subnet.parse("192.168.1.10/24"))
        #expect(Subnet.format(n.network) == "192.168.1.0")
        #expect(Subnet.format(n.broadcast) == "192.168.1.255")
        #expect(Subnet.format(n.firstHost) == "192.168.1.1")
        #expect(Subnet.format(n.lastHost) == "192.168.1.254")
        #expect(Subnet.format(n.mask) == "255.255.255.0")
        #expect(Subnet.format(n.wildcard) == "0.0.0.255")
        #expect(n.hostCount == 254)
        #expect(Subnet.parse("10.1.2.3/0")?.hostCount == 4_294_967_294)
        let p2p = try #require(Subnet.parse("10.0.0.1/31"))
        #expect(p2p.hostCount == 2 && !p2p.hasBroadcast)
        #expect(Subnet.format(p2p.firstHost) == "10.0.0.0" && Subnet.format(p2p.lastHost) == "10.0.0.1")
        let one = try #require(Subnet.parse("10.0.0.7/32"))
        #expect(one.hostCount == 1 && !one.hasBroadcast)
        #expect(Subnet.format(one.firstHost) == "10.0.0.7" && Subnet.format(one.lastHost) == "10.0.0.7")
    }
}
