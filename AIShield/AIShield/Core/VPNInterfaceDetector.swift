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

    /// iOS's own always-on tunnels, seen on a real iPhone with no VPN app involved (utun0 and
    /// utun4): IPv4 192.0.0.6 and IPv6 fd74:6572:6d6e:7573::/64 (the ULA spells "termnus").
    /// 192.0.0.0/24 is IETF special-purpose space (iOS also uses 192.0.0.2 for 464XLAT on
    /// cellular); consumer VPNs assign 10/8, 100.64/10, 172.16/12 or public space instead.
    static let systemIPv6Prefix: [UInt16] = [0xfd74, 0x6572, 0x6d6e, 0x7573]

    /// An address a VPN would assign: not link-local, not unspecified, and not one of iOS's
    /// own system-tunnel ranges above.
    static func isRoutable(_ address: String) -> Bool {
        let a = address.lowercased().split(separator: "%").first.map(String.init) ?? address
        if a.contains(":") {
            guard let groups = IPClassifier.parseIPv6(a) else { return false }
            if Array(groups.prefix(4)) == systemIPv6Prefix { return false }
            return groups[0] & 0xffc0 != 0xfe80 && groups.contains { $0 != 0 }
        }
        let octets = a.split(separator: ".").compactMap { UInt8($0) }
        guard octets.count == 4 else { return false }
        if octets[0] == 192 && octets[1] == 0 && octets[2] == 0 { return false }
        return !(octets[0] == 169 && octets[1] == 254) && octets != [0, 0, 0, 0]
    }
}
