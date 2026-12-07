import Foundation

/// One network interface as reported by getifaddrs().
struct InterfaceRecord: Hashable, Sendable {
    var name: String
    /// IFF_UP and IFF_RUNNING both set.
    var isUp: Bool
    /// Numeric addresses on the interface (IPv4 and IPv6).
    var addresses: [String]
}

/// Finds active VPN tunnels from the phone's interface list.
///
/// VPN apps built on Apple's NetworkExtension (ExpressVPN, NordVPN, Mullvad, WireGuard…)
/// create a `utun` interface, but iOS also keeps several `utun` interfaces of its own for
/// iCloud, Continuity and similar services. Those carry only IPv6 link-local (fe80::)
/// addresses. A VPN tunnel is assigned a routable address, which is what tells them apart.
enum VPNInterfaceDetector {
    /// `ipsec` is deliberately excluded: carriers' Wi-Fi Calling runs over ipsec interfaces with
    /// routable addresses, which would look like a VPN. App VPNs (NetworkExtension) use utun.
    static let tunnelPrefixes = ["utun", "tun", "tap", "wg"]

    static func activeTunnels(_ interfaces: [InterfaceRecord]) -> [String] {
        var names: [String] = []
        for i in interfaces where i.isUp && tunnelPrefixes.contains(where: { i.name.hasPrefix($0) }) {
            if i.addresses.contains(where: isRoutable), !names.contains(i.name) { names.append(i.name) }
        }
        return names.sorted()
    }

    /// Any IPv4 address except link-local 169.254/16, or any IPv6 address except link-local fe80::/10.
    static func isRoutable(_ address: String) -> Bool {
        let a = address.lowercased().split(separator: "%").first.map(String.init) ?? address
        if a.contains(":") {
            guard let groups = IPClassifier.parseIPv6(a) else { return false }
            return groups[0] & 0xffc0 != 0xfe80 && groups.contains { $0 != 0 }
        }
        let octets = a.split(separator: ".").compactMap { UInt8($0) }
        guard octets.count == 4 else { return false }
        return !(octets[0] == 169 && octets[1] == 254) && octets != [0, 0, 0, 0]
    }
}
