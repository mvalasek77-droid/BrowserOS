import Foundation

/// Max: verifies the user's own sites in every scan (certificate and DNS). See `WatchedSites`.
struct WatchedSitesCheck: SecurityCheck {
    let name = "Watched sites"
    let category = FindingCategory.network

    func run() async -> [Finding] {
        guard PlanTier.stored >= .max else { return [] }
        let hosts = WatchedSitesStore.hosts
        guard !hosts.isEmpty else { return [] }
        let session = Probe.makeSession(timeout: 6)
        defer { session.finishTasksAndInvalidate() }
        let observations = await withTaskGroup(of: WatchedSites.Observation.self) { group in
            for host in hosts {
                group.addTask {
                    let tls = Started { await TLSInterceptionCheck.probe(host) }
                    let system = Started { await SystemResolver.resolve(host) }
                    let doh = Started { await DoHResolver.resolve(host, session: session) }
                    return WatchedSites.Observation(host: host, tls: await tls.value, systemAnswers: await system.value, dohAnswers: await doh.value)
                }
            }
            var out: [WatchedSites.Observation] = []
            for await o in group { out.append(o) }
            return out
        }
        return WatchedSites.evaluate(observations)
    }
}

/// The watched list, in UserDefaults (host names only).
enum WatchedSitesStore {
    static let key = "watchedSites"

    static var hosts: [String] {
        get { UserDefaults.standard.stringArray(forKey: key) ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// Full audit: runs the DNS deep dive inside a scan and reports its verdict as a finding.
struct DNSDeepDiveCheck: SecurityCheck {
    let name = "DNS deep dive"
    let category = FindingCategory.network

    func run() async -> [Finding] {
        let report = await DNSDeepDiveRunner.run(askLocalServer: true)
        let severity: Severity
        switch report.verdict {
        case .tampering: severity = .critical
        case .meddling: severity = .warning
        case .handledLocally: severity = .info
        case .honest: severity = .pass
        case .offline: return []
        }
        return [Finding(id: "network.audit.dns", category: .network,
                        title: "DNS deep dive: \(report.headline)",
                        detail: report.explanation,
                        severity: severity,
                        recommendation: report.actions.isEmpty ? nil : report.actions.joined(separator: "\n"),
                        aiContext: report.aiSummary)]
    }
}
