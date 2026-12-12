import Foundation
import Network

/// Re-scans the network whenever the connection changes (new Wi-Fi, cellular handover,
/// VPN toggled), because that's when a hostile network would show up.
@MainActor
final class NetworkWatcher: ObservableObject {
    @Published private(set) var interfaceDescription = "Unknown"
    private let monitor = NWPathMonitor()
    private var lastSignature: String?
    private var debounce: Task<Void, Never>?
    private weak var engine: ScanEngine?

    func start(engine: ScanEngine) {
        self.engine = engine
        monitor.pathUpdateHandler = { [weak self] path in
            let signature = Self.signature(of: path)
            let description = Self.describe(path)
            Task { @MainActor in self?.handle(signature: signature, description: description) }
        }
        monitor.start(queue: DispatchQueue(label: "aishield.netwatch"))
    }

    private func handle(signature: String, description: String) {
        interfaceDescription = description
        defer { lastSignature = signature }
        guard let last = lastSignature, last != signature else { return }  // ignore the initial callback
        guard UserDefaults.standard.object(forKey: AppSettings.monitorNetworkChanges) as? Bool ?? true else { return }
        guard signature.hasPrefix("satisfied") else { return }

        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000) // let DHCP/DNS settle
            guard !Task.isCancelled else { return }
            await self?.engine?.runNetworkScan()
        }
    }

    nonisolated private static func signature(of path: NWPath) -> String {
        let names = path.availableInterfaces.map { "\($0.name)/\($0.type)" }.sorted().joined(separator: ",")
        return "\(path.status == .satisfied ? "satisfied" : "down")|\(names)"
    }

    nonisolated private static func describe(_ path: NWPath) -> String {
        guard path.status == .satisfied else { return "Offline" }
        if path.usesInterfaceType(.wifi) { return "Wi-Fi" }
        if path.usesInterfaceType(.cellular) { return "Cellular" }
        if path.usesInterfaceType(.wiredEthernet) { return "Ethernet" }
        return "Connected"
    }
}
