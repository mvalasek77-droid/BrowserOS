#if DEBUG
import Foundation
import Darwin
import os

/// DEBUG-only diagnostics for VPN detection. Logs exactly what iOS reports so we can
/// tell why a connected VPN is or isn't recognised, without changing any detection rule.
enum VPNProbeLog {
    private static let log = Logger(subsystem: "com.aishield.app", category: "probe")

    /// Unified log plus stdout, so `devicectl device process launch --console` shows it too.
    private static func emit(_ line: String, error: Bool = false) {
        if error { log.error("\(line, privacy: .public)") } else { log.notice("\(line, privacy: .public)") }
        print("[AIShield] \(line)")
    }

    static func report(settings: [String: Any]) {
        let scoped = (settings["__SCOPED__"] as? [String: Any])?.keys.sorted() ?? []
        let http = (settings[kCFNetworkProxiesHTTPEnable as String] as? NSNumber)?.boolValue ?? false
        let pac = (settings[kCFNetworkProxiesProxyAutoConfigEnable as String] as? NSNumber)?.boolValue ?? false
        let scopedPresent = settings["__SCOPED__"] != nil
        let keys = settings.keys.sorted().joined(separator: ",")
        emit("probe.proxy scoped=[\(scoped.joined(separator: ","))] scopedPresent=\(scopedPresent) http=\(http) pac=\(pac) keys=\(keys)")

        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else {
            emit("probe.ifaddrs failed", error: true)
            return
        }
        defer { freeifaddrs(head) }

        var index = 0
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            let name = String(cString: ifa.ifa_name)
            let flags = Int32(bitPattern: ifa.ifa_flags)
            var address = "none"
            if let sa = ifa.ifa_addr {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len),
                               &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    address = String(cString: host)
                }
            }
            let family = ifa.ifa_addr.map { $0.pointee.sa_family } ?? 0
            emit("probe.if[\(index)] name=\(name) family=\(family) up=\((flags & IFF_UP) != 0) running=\((flags & IFF_RUNNING) != 0) p2p=\((flags & IFF_POINTOPOINT) != 0) addr=\(address)")
            index += 1
        }
        emit("probe.if count=\(index)")
    }
}
#endif
