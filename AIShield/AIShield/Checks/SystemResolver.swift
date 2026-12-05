import Foundation
import Darwin

/// Resolves names through the device's configured resolver (whatever DNS the current
/// network hands out), which is exactly the path an attacker on the network can poison.
enum SystemResolver {
    static func resolve(_ host: String) async -> [String] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: resolveBlocking(host))
            }
        }
    }

    private static func resolveBlocking(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &result) == 0, let first = result else { return [] }
        defer { freeaddrinfo(first) }

        var addresses: [String] = []
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let info = cursor {
            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            if let sa = info.pointee.ai_addr {
                switch Int32(sa.pointee.sa_family) {
                case AF_INET:
                    sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sin in
                        var addr = sin.pointee.sin_addr
                        inet_ntop(AF_INET, &addr, &buffer, socklen_t(buffer.count))
                    }
                case AF_INET6:
                    sa.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { sin6 in
                        var addr = sin6.pointee.sin6_addr
                        inet_ntop(AF_INET6, &addr, &buffer, socklen_t(buffer.count))
                    }
                default:
                    break
                }
            }
            let s = String(cString: buffer)
            if !s.isEmpty && !addresses.contains(s) { addresses.append(s) }
            cursor = info.pointee.ai_next
        }
        return addresses
    }
}

/// DNS-over-HTTPS lookups, addressed by IP so they don't depend on the (possibly poisoned) local resolver.
enum DoHResolver {
    private struct Response: Decodable {
        struct Answer: Decodable { let type: Int; let data: String }
        let Status: Int
        let Answer: [Answer]?
    }

    private static let endpoints = [
        "https://1.1.1.1/dns-query",
        "https://8.8.8.8/resolve",
    ]

    /// Returns A and AAAA records, or nil if every DoH endpoint failed.
    static func resolve(_ host: String, session: URLSession) async -> [String]? {
        for endpoint in endpoints {
            var answers: [String] = []
            var ok = false
            for type in ["A", "AAAA"] {
                guard var comps = URLComponents(string: endpoint) else { continue }
                comps.queryItems = [URLQueryItem(name: "name", value: host), URLQueryItem(name: "type", value: type)]
                guard let url = comps.url else { continue }
                var request = URLRequest(url: url)
                request.setValue("application/dns-json", forHTTPHeaderField: "Accept")
                guard let result = try? await session.data(for: request),
                      (result.1 as? HTTPURLResponse)?.statusCode == 200,
                      let decoded = try? JSONDecoder().decode(Response.self, from: result.0) else { continue }
                ok = true
                answers += (decoded.Answer ?? []).filter { $0.type == 1 || $0.type == 28 }.map(\.data)
            }
            if ok { return answers }
        }
        return nil
    }
}
