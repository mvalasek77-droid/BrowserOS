import Foundation

struct DNSIntegrityCheck: SecurityCheck {
    let name = "DNS integrity"
    let category = FindingCategory.network

    func run() async -> [Finding] {
        let session = Probe.makeSession(timeout: 6)
        defer { session.finishTasksAndInvalidate() }

        let canaryResults = Started { () -> [String: [String]] in
            await withTaskGroup(of: (String, [String]).self) { group in
                for host in DNSIntegrityEvaluator.canaries.keys {
                    group.addTask { (host, await SystemResolver.resolve(host)) }
                }
                var out: [String: [String]] = [:]
                for await (host, answers) in group { out[host] = answers }
                return out
            }
        }

        let observations = Started { () -> [DNSObservation] in
            await withTaskGroup(of: DNSObservation.self) { group in
                for host in DNSIntegrityEvaluator.comparisonHosts {
                    group.addTask {
                        let system = Started { await SystemResolver.resolve(host) }
                        let doh = Started { await DoHResolver.resolve(host, session: session) }
                        return DNSObservation(host: host, systemAnswers: await system.value, dohAnswers: await doh.value)
                    }
                }
                var out: [DNSObservation] = []
                for await obs in group { out.append(obs) }
                return out
            }
        }

        let probeHost = DNSIntegrityEvaluator.makeNXProbeHost()
        let nxAnswers = Started { await SystemResolver.resolve(probeHost) }

        // Ask Cloudflare's resolver directly over UDP who it is, to catch DNS interception in transit.
        let transit = Started { () -> [DNSTransitObservation] in
            await withTaskGroup(of: DNSTransitObservation.self) { group in
                for server in DNSIntegrityEvaluator.transitServers {
                    group.addTask { await UDPDNSProbe.ask(server: server, name: "id.server", type: .txt, class: .chaos) }
                }
                var out: [DNSTransitObservation] = []
                for await r in group { out.append(r) }
                return out
            }
        }

        let canaries = await canaryResults.value
        let obs = await observations.value
        let nx = await nxAnswers.value
        let transitResults = await transit.value

        // Offline: nothing resolved at all. Don't report a clean bill of health.
        if canaries.values.allSatisfy(\.isEmpty) && obs.allSatisfy({ $0.systemAnswers.isEmpty && ($0.dohAnswers ?? []).isEmpty }) {
            return [Finding(id: DNSIntegrityEvaluator.checkID, category: .network,
                            title: "DNS check could not run",
                            detail: "No names could be resolved. You may be offline.",
                            severity: .info)]
        }

        return DNSIntegrityEvaluator.evaluate(canaries: canaries, observations: obs,
                                              nxProbeHost: probeHost, nxProbeAnswers: nx, transit: transitResults)
    }
}
