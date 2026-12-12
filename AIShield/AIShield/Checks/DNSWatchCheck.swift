import Foundation
import Network

/// Runs a light DNS deep dive in every scan (manual, on network change and in the background)
/// and compares it with what this network's DNS looked like before. See `DNSWatch`.
struct DNSWatchCheck: SecurityCheck {
    let name = "DNS watch"
    let category = FindingCategory.network

    func run() async -> [Finding] {
        let path = await NetworkPathCheck.currentPath()
        guard path.status == .satisfied else { return [] }
        let interface = path.usesInterfaceType(.wifi) ? "wifi" : path.usesInterfaceType(.cellular) ? "cellular"
            : path.usesInterfaceType(.wiredEthernet) ? "ethernet" : "other"
        let servers = DNSDeepDiveRunner.configuredServers()
        let vpn = !VPNInterfaceDetector.activeTunnels(ProxyVPNCheck.interfaces()).isEmpty
        let key = DNSWatch.networkKey(interface: interface, servers: servers, vpn: vpn)

        let previous = DNSProfileStore.profile(for: key)
        let known = previous.flatMap { p in p.egressIP.flatMap { ip in p.egressOwner.map { (ip: ip, owner: $0) } } }
        let observation = await DNSDeepDiveRunner.observe(includeSites: false, knownOwner: known)

        // Nothing answered: offline or captive portal. Don't learn or compare.
        guard observation.resolverEgressIP != nil || observation.cloudflare.answered || observation.dohWorks == true else { return [] }

        let outcome = DNSWatch.check(previous: previous, current: DNSProfile(networkKey: key, observation: observation))
        DNSProfileStore.save(outcome.stored, pending: outcome.pending)
        return outcome.findings
    }
}

/// Per-network DNS profiles, in UserDefaults (a few hundred bytes each, at most 30 networks).
enum DNSProfileStore {
    private static let profilesKey = "dnsProfiles"
    private static let pendingKey = "dnsProfilesPending"
    private static let lock = NSLock()

    static func profile(for key: String) -> DNSProfile? {
        lock.withLock { load(profilesKey)[key] }
    }

    static func save(_ profile: DNSProfile, pending: DNSProfile?) {
        lock.withLock {
            var all = load(profilesKey)
            all[profile.networkKey] = profile
            write(DNSWatch.prune(all), profilesKey)
            var waiting = load(pendingKey)
            waiting[profile.networkKey] = pending
            write(waiting, pendingKey)
        }
    }

    /// The user confirmed the DNS changes were theirs: adopt them as each network's normal.
    static func acceptPendingChanges() {
        lock.withLock {
            var all = load(profilesKey)
            for (key, profile) in load(pendingKey) { all[key] = profile }
            write(DNSWatch.prune(all), profilesKey)
            write([:], pendingKey)
        }
    }

    static var hasPendingChanges: Bool { lock.withLock { !load(pendingKey).isEmpty } }

    /// Forget every network (Settings > DNS Deep Dive > Forget networks).
    static func reset() {
        lock.withLock {
            UserDefaults.standard.removeObject(forKey: profilesKey)
            UserDefaults.standard.removeObject(forKey: pendingKey)
        }
    }

    private static func load(_ key: String) -> [String: DNSProfile] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: DNSProfile].self, from: data)) ?? [:]
    }

    private static func write(_ value: [String: DNSProfile], _ key: String) {
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: key) }
    }
}
