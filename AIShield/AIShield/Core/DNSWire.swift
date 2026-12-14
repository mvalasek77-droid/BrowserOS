import Foundation

/// Minimal DNS wire format (RFC 1035): enough to send one question over raw UDP and read
/// the answer back, without relying on the system resolver.
enum DNSWire {
    enum RecordType: UInt16 { case a = 1, txt = 16, aaaa = 28 }
    enum RecordClass: UInt16 { case internet = 1, chaos = 3 }

    struct Record: Hashable {
        var type: UInt16
        var data: [UInt8]

        /// TXT character-strings joined per record.
        var text: String? {
            guard type == RecordType.txt.rawValue else { return nil }
            var i = 0, out = ""
            while i < data.count {
                let len = Int(data[i]); i += 1
                guard i + len <= data.count else { return nil }
                out += String(decoding: data[i..<(i + len)], as: UTF8.self)
                i += len
            }
            return out
        }
    }

    struct Response: Hashable {
        var id: UInt16
        var isResponse: Bool
        var rcode: Int
        var answers: [Record]
    }

    static func query(id: UInt16, name: String, type: RecordType, class qclass: RecordClass = .internet) -> [UInt8] {
        var bytes: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xff),
                              0x01, 0x00, // standard query, recursion desired
                              0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
        for label in name.split(separator: ".") {
            let utf8 = Array(label.utf8.prefix(63))
            bytes.append(UInt8(utf8.count))
            bytes += utf8
        }
        bytes.append(0)
        bytes += [UInt8(type.rawValue >> 8), UInt8(type.rawValue & 0xff),
                  UInt8(qclass.rawValue >> 8), UInt8(qclass.rawValue & 0xff)]
        return bytes
    }

    static func parse(_ bytes: [UInt8]) -> Response? {
        guard bytes.count >= 12 else { return nil }
        func u16(_ i: Int) -> UInt16? { i + 1 < bytes.count ? UInt16(bytes[i]) << 8 | UInt16(bytes[i + 1]) : nil }
        guard let id = u16(0), let flags = u16(2), let qd = u16(4), let an = u16(6) else { return nil }

        /// Returns the index just past a (possibly compressed) name.
        func skipName(_ start: Int) -> Int? {
            var i = start
            var hops = 0
            while i < bytes.count {
                let len = bytes[i]
                if len == 0 { return i + 1 }
                if len & 0xC0 == 0xC0 { return i + 2 <= bytes.count ? i + 2 : nil } // pointer ends the name
                i += 1 + Int(len)
                hops += 1
                if hops > 128 { return nil }
            }
            return nil
        }

        var i = 12
        for _ in 0..<qd {
            guard let end = skipName(i), end + 4 <= bytes.count else { return nil }
            i = end + 4
        }
        var answers: [Record] = []
        for _ in 0..<an {
            guard let end = skipName(i), let type = u16(end), let rdlen = u16(end + 8) else { return nil }
            let start = end + 10
            guard start + Int(rdlen) <= bytes.count else { return nil }
            answers.append(Record(type: type, data: Array(bytes[start..<(start + Int(rdlen))])))
            i = start + Int(rdlen)
        }
        return Response(id: id, isResponse: flags & 0x8000 != 0, rcode: Int(flags & 0x000F), answers: answers)
    }
}

/// The result of asking Cloudflare's resolver directly, over plain UDP, who it is.
/// Cloudflare answers the CHAOS-class "id.server" TXT query with the three-letter airport
/// code of the data center that served it. A network that silently intercepts DNS answers
/// from its own resolver instead, which replies differently or not at all.
enum DNSTransitObservation: Hashable, Sendable {
    case answered(rcode: Int, texts: [String])
    case noResponse
}

extension DNSIntegrityEvaluator {
    static let transitServers = ["1.1.1.1", "1.0.0.1"]

    static func isGenuineCloudflareID(_ text: String) -> Bool {
        text.count == 3 && text.allSatisfy { $0.isASCII && $0.isUppercase }
    }

    static func evaluateTransit(_ results: [DNSTransitObservation]) -> Finding? {
        if results.contains(where: { if case .answered(_, let t) = $0 { return t.contains(where: isGenuineCloudflareID) }; return false }) {
            return nil // reached the real resolver
        }
        let answered = results.compactMap { r -> String? in
            if case .answered(let rcode, let texts) = r { return texts.first ?? "error code \(rcode)" }
            return nil
        }
        if let reply = answered.first {
            return Finding(
                id: "\(checkID).transit", category: .network,
                title: "DNS requests are being intercepted",
                detail: "AI Threat Scan sent a lookup straight to Cloudflare's resolver (1.1.1.1), but something else answered (\"\(reply)\"). Something is redirecting DNS traffic to its own server, which lets it control where your apps connect. VPNs such as ExpressVPN, NordVPN and Mullvad do exactly this on purpose to stop DNS leaks, so if you use one, this is expected.",
                severity: .warning,
                recommendation: "If you use a VPN, find out whether it's the cause:\n" + VPNContext.selfTestText + "\nWithout a VPN, this is expected on some work, school and hotel networks; anywhere else, use cellular data instead of this network.",
                aiContext: "Intercepted DNS is the groundwork for sending you to AI-generated clone sites without changing the address you see.")
        }
        return Finding(
            id: "\(checkID).transit", category: .network,
            title: "Network blocks outside DNS",
            detail: "Direct lookups to public resolvers got no reply. Many networks block them; it isn't an attack by itself, but it means this network decides how every name is resolved.",
            severity: .info)
    }
}
