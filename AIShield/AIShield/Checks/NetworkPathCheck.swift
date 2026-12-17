import Foundation
import Network

/// Describes the current connection. On its own this isn't an attack signal, but it
/// sets the context (public Wi-Fi without a VPN is where most interception happens).
struct NetworkPathCheck: SecurityCheck {
    let name = "Connection"
    let category = FindingCategory.network

    func run() async -> [Finding] {
        let path = await Self.currentPath()
        guard path.status == .satisfied else {
            return [Finding(id: "network.path", category: .network, title: "Offline",
                            detail: "No network connection, so network checks can't run.", severity: .info)]
        }
        let usesWiFi = path.usesInterfaceType(.wifi)
        let usesCell = path.usesInterfaceType(.cellular)
        let usesTunnel = path.availableInterfaces.contains { $0.type == .other && $0.name.hasPrefix("utun") }
        let kind = usesWiFi ? "Wi-Fi" : (usesCell ? "cellular data" : (path.usesInterfaceType(.wiredEthernet) ? "Ethernet" : "another network"))

        if usesWiFi && !usesTunnel {
            return [Finding(
                id: "network.path", category: .network,
                title: "Connected over Wi-Fi without a VPN",
                detail: "Anyone running the Wi-Fi network (or impersonating it) can see which sites you visit and attempt the attacks the other checks look for.",
                severity: .info,
                recommendation: "On public or unfamiliar Wi-Fi, use a VPN you trust or cellular data, and turn on Settings > Wi-Fi > ⓘ > Private Wi-Fi Address.",
                aiContext: "Rogue \"evil twin\" hotspots with automated captive portals are cheap to deploy at airports and cafés.")]
        }
        return [Finding(id: "network.path", category: .network,
                        title: "Connected over \(kind)",
                        detail: usesTunnel ? "Traffic leaves through a VPN tunnel." : "Cellular connections are much harder to intercept than Wi-Fi.",
                        severity: .pass)]
    }

    static func currentPath() async -> NWPath {
        await withCheckedContinuation { continuation in
            let monitor = NWPathMonitor()
            let once = OnceFlag()
            monitor.pathUpdateHandler = { path in
                guard once.claim() else { return }
                monitor.cancel()
                continuation.resume(returning: path)
            }
            monitor.start(queue: DispatchQueue(label: "aishield.path.once"))
        }
    }
}

final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var used = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}
