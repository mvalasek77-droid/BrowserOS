import Foundation

/// Classifies IP address strings so DNS answers can be checked for redirection to
/// private / reserved space (a classic sign of DNS hijacking on a hostile network).
enum IPClassifier {
    enum Kind: String {
        case publicAddress = "public"
        case privateNetwork = "private (RFC 1918 / ULA)"
        case loopback = "loopback"
        case linkLocal = "link-local"
        case carrierGradeNAT = "carrier-grade NAT"
        case unspecified = "unspecified"
        case multicast = "multicast"
        case reserved = "reserved"
        case invalid = "invalid"
    }

    static func classify(_ address: String) -> Kind {
        if let octets = parseIPv4(address) {
            return classifyIPv4(octets)
        }
        if let groups = parseIPv6(address) {
            return classifyIPv6(groups)
        }
        return .invalid
    }

    /// True for anything a public domain should never resolve to.
    static func isBogon(_ address: String) -> Bool {
        let kind = classify(address)
        return kind != .publicAddress && kind != .invalid
    }

    static func isIPLiteral(_ host: String) -> Bool {
        var h = host
        if h.hasPrefix("[") && h.hasSuffix("]") { h = String(h.dropFirst().dropLast()) }
        return parseIPv4(h) != nil || parseIPv6(h) != nil
    }

    // MARK: IPv4

    static func parseIPv4(_ s: String) -> [UInt8]? {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var out: [UInt8] = []
        for p in parts {
            guard !p.isEmpty, p.count <= 3, p.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let v = Int(p), v <= 255 else { return nil }
            out.append(UInt8(v))
        }
        return out
    }

    private static func classifyIPv4(_ o: [UInt8]) -> Kind {
        switch (o[0], o[1]) {
        case (0, _): return .unspecified
        case (10, _): return .privateNetwork
        case (100, 64...127): return .carrierGradeNAT
        case (127, _): return .loopback
        case (169, 254): return .linkLocal
        case (172, 16...31): return .privateNetwork
        case (192, 168): return .privateNetwork
        case (192, 0) where o[2] == 0 || o[2] == 2: return .reserved      // 192.0.0/24, TEST-NET-1
        case (198, 18...19): return .reserved                            // benchmarking
        case (198, 51) where o[2] == 100: return .reserved              // TEST-NET-2
        case (203, 0) where o[2] == 113: return .reserved               // TEST-NET-3
        case (224...239, _): return .multicast
        case (240...255, _): return .reserved
        default: return .publicAddress
        }
    }

    // MARK: IPv6

    /// Parses an IPv6 address into 8 16-bit groups. Supports `::` compression and a trailing dotted IPv4.
    static func parseIPv6(_ input: String) -> [UInt16]? {
        var s = input
        if let pct = s.firstIndex(of: "%") { s = String(s[..<pct]) } // drop zone id
        guard s.contains(":") else { return nil }

        let halves = s.components(separatedBy: "::")
        guard halves.count <= 2 else { return nil }

        func parseGroups(_ part: String) -> [UInt16]? {
            if part.isEmpty { return [] }
            var groups: [UInt16] = []
            let pieces = part.split(separator: ":", omittingEmptySubsequences: false)
            for (i, piece) in pieces.enumerated() {
                if i == pieces.count - 1, piece.contains("."), let v4 = parseIPv4(String(piece)) {
                    groups.append(UInt16(v4[0]) << 8 | UInt16(v4[1]))
                    groups.append(UInt16(v4[2]) << 8 | UInt16(v4[3]))
                    continue
                }
                guard !piece.isEmpty, piece.count <= 4, let v = UInt16(piece, radix: 16) else { return nil }
                groups.append(v)
            }
            return groups
        }

        guard let head = parseGroups(halves[0]) else { return nil }
        if halves.count == 1 {
            return head.count == 8 ? head : nil
        }
        guard let tail = parseGroups(halves[1]) else { return nil }
        let missing = 8 - head.count - tail.count
        guard missing >= 1 else { return nil }
        return head + Array(repeating: 0, count: missing) + tail
    }

    private static func classifyIPv6(_ g: [UInt16]) -> Kind {
        if g.allSatisfy({ $0 == 0 }) { return .unspecified }
        if g[0..<7].allSatisfy({ $0 == 0 }) && g[7] == 1 { return .loopback }
        // IPv4-mapped ::ffff:a.b.c.d -> classify the embedded IPv4 address
        if g[0..<5].allSatisfy({ $0 == 0 }) && g[5] == 0xffff {
            let o = [UInt8(g[6] >> 8), UInt8(g[6] & 0xff), UInt8(g[7] >> 8), UInt8(g[7] & 0xff)]
            return classifyIPv4(o)
        }
        if g[0] & 0xfe00 == 0xfc00 { return .privateNetwork }   // fc00::/7 unique local
        if g[0] & 0xffc0 == 0xfe80 { return .linkLocal }        // fe80::/10
        if g[0] & 0xff00 == 0xff00 { return .multicast }        // ff00::/8
        if g[0] == 0x2001 && g[1] == 0x0db8 { return .reserved } // documentation
        return .publicAddress
    }
}
