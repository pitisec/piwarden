import Foundation

/// An IPv4 address with a mask: `a.b.c.d/n`, `a.b.c.d/m.m.m.m` or `a.b.c.d m.m.m.m`.
public struct Subnet: Sendable, Equatable {
    public let address: UInt32
    /// 0–32.
    public let prefixLength: Int

    public init(address: UInt32, prefixLength: Int) {
        self.address = address
        self.prefixLength = prefixLength
    }

    public var mask: UInt32 { prefixLength == 0 ? 0 : UInt32.max << UInt32(32 - prefixLength) }
    public var wildcard: UInt32 { ~mask }
    public var network: UInt32 { address & mask }
    public var broadcast: UInt32 { network | wildcard }
    /// /31 (RFC 3021) and /32 have no broadcast address: every address is a host.
    public var hasBroadcast: Bool { prefixLength < 31 }
    public var firstHost: UInt32 { hasBroadcast ? network + 1 : network }
    public var lastHost: UInt32 { hasBroadcast ? broadcast - 1 : broadcast }
    public var hostCount: UInt64 { UInt64(lastHost - firstHost) + 1 }

    /// nil for anything else, including a mask that is not one run of ones.
    public static func parse(_ text: String) -> Subnet? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 40 else { return nil }
        let parts: [Substring]
        if text.contains("/") {
            parts = text.split(separator: "/", omittingEmptySubsequences: false)
        } else {
            parts = text.split(whereSeparator: \.isWhitespace)
        }
        guard parts.count == 2, let address = parseAddress(parts[0]) else { return nil }
        let maskText = parts[1]
        if !maskText.isEmpty, maskText.allSatisfy({ $0.isASCII && $0.isNumber }), maskText.count <= 2,
            maskText == "0" || !maskText.hasPrefix("0") {
            guard let length = Int(maskText), (0...32).contains(length) else { return nil }
            return Subnet(address: address, prefixLength: length)
        }
        guard let mask = parseAddress(maskText) else { return nil }
        let length = mask.leadingZeroBitCount == 0 ? (~mask).leadingZeroBitCount : 0
        guard Subnet(address: 0, prefixLength: length).mask == mask else { return nil }
        return Subnet(address: address, prefixLength: length)
    }

    public static func format(_ address: UInt32) -> String {
        [24, 16, 8, 0].map { String((address >> UInt32($0)) & 0xFF) }.joined(separator: ".")
    }

    /// Four decimal octets 0–255, no leading zeros (except "0" itself), nothing else.
    private static func parseAddress(_ text: Substring) -> UInt32? {
        let octets = text.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return nil }
        var value: UInt32 = 0
        for octet in octets {
            guard !octet.isEmpty, octet.count <= 3, octet.allSatisfy({ $0.isASCII && $0.isNumber }),
                octet == "0" || !octet.hasPrefix("0"), let n = UInt32(octet), n <= 255
            else { return nil }
            value = value << 8 | n
        }
        return value
    }
}
