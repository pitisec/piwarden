import Foundation

/// The network calculator: an IPv4 address with a mask typed in Tools without a prefix (`192.168.1.10/24`) answers with
/// the network, the host range, the broadcast address and the mask, as rows with short labels. Return copies the value.
/// From nextsol's `SubnetProvider`.
public struct SubnetTool: PaletteTool {
    public let id = "subnet"
    public let prefixes: [String] = []
    public let answersWithoutPrefix = true
    public let symbol = "network"
    public var name: String { String(localized: "Network Calculator", bundle: .module) }
    public var summary: String { String(localized: "Type an IPv4 address with a mask, like 192.168.1.10/24", bundle: .module) }

    private let access: any ClipboardTextAccess
    private let locale: Locale

    public init(access: any ClipboardTextAccess, locale: Locale = .current) {
        self.access = access
        self.locale = locale
    }

    public func results(for query: ToolQuery) async -> ToolSection {
        let title = String(localized: "Network", bundle: .module)
        guard query.prefix == nil else { return ToolSection(title: title, rows: []) }
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let subnet = Subnet.parse(text) else { return ToolSection(title: title, rows: []) }
        let f = Subnet.format
        let network = "\(f(subnet.network))/\(subnet.prefixLength)"
        // The labels are nextsol's: short, technical, the same in every language.
        var rows: [(id: String, label: String, value: String, shown: String?, subtitle: String)] = [
            ("network", "net", network, nil, text),
            ("hosts", "ips", "\(f(subnet.firstHost))-\(f(subnet.lastHost))",
             "\(f(subnet.firstHost)) – \(f(subnet.lastHost))", Self.hosts(subnet.hostCount, locale: locale)),
        ]
        if subnet.hasBroadcast {
            rows.append(("broadcast", "bc", f(subnet.broadcast), nil, "broadcast"))
        }
        rows.append(("mask", "mask", f(subnet.mask), nil, "wild " + f(subnet.wildcard)))
        return ToolSection(title: title, rows: rows.map { row in
            ToolResult(id: row.id, title: row.label + " " + (row.shown ?? row.value), subtitle: row.subtitle, symbol: symbol,
                       returnTitle: String(localized: "Copy", bundle: .module), perform: copying(row.value))
        })
    }

    /// "1 host", "254 hosts", "16,777,214 hosts" (in Polish "2 hosty", "5 hostów"), the number in `locale`'s format.
    static func hosts(_ count: UInt64, locale: Locale = .current) -> String {
        String(localized: "\(Int64(count)) hosts", bundle: .module, locale: locale)
    }

    /// Writes `text` to the clipboard as plain text, and the palette says so as it closes.
    private func copying(_ text: String) -> @MainActor @Sendable () async -> ToolOutcome {
        let access = access
        return {
            access.write(text)
            return .dismiss(flash: String(localized: "Copied", bundle: .module))
        }
    }
}
