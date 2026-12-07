import Foundation
import Network
import Darwin
#if canImport(resolv)
import resolv
#endif

/// Takes every measurement for the DNS deep dive (about 10 seconds), then hands them to
/// `DNSDeepDiveEvaluator`. Nothing here opens a web page; it only sends DNS questions,
/// TLS handshakes and two registry lookups.
enum DNSDeepDiveRunner {
    static func run(progress: @escaping @Sendable (String) -> Void = { _ in }) async -> DNSDeepDiveReport {
        await DNSDeepDiveEvaluator.evaluate(observe(progress: progress))
    }

    /// - Parameters:
    ///   - includeSites: certificate checks on banking sites (skipped by the DNS watch, because
    ///     the HTTPS interception check already does them in every scan).
    ///   - knownOwner: reuse an owner already looked up for this resolver address instead of
    ///     asking the registry again.
    static func observe(includeSites: Bool = true, knownOwner: (ip: String, owner: String)? = nil,
                        progress: @escaping @Sendable (String) -> Void = { _ in }) async -> DNSDeepDiveObservation {
        var o = DNSDeepDiveObservation()
        let session = Probe.makeSession(timeout: 6)
        defer { session.finishTasksAndInvalidate() }

        progress("Reading your DNS settings")
        o.configuredServers = configuredServers()
        o.vpnActive = !VPNInterfaceDetector.activeTunnels(ProxyVPNCheck.interfaces()).isEmpty

        progress("Asking Cloudflare and Google directly")
        async let cloudflare = timed { await UDPDNSProbe.ask(server: "1.1.1.1", name: "id.server", type: .txt, class: .chaos) }
        async let google = timed { await UDPDNSProbe.ask(server: "8.8.8.8", name: "o-o.myaddr.l.google.com", type: .txt, class: .internet) }
        async let interceptorBanner = UDPDNSProbe.ask(server: "1.1.1.1", name: "version.bind", type: .txt, class: .chaos)
        let firstServer = o.configuredServers.first
        async let localBanner: DNSTransitObservation = {
            guard let firstServer else { return .noResponse }
            return await UDPDNSProbe.ask(server: firstServer, name: "version.bind", type: .txt, class: .chaos)
        }()
        async let doh = DoHResolver.resolve("www.apple.com", session: session)
        async let dot = tcpReachable(host: "1.1.1.1", port: 853)

        progress("Checking the answers are honest")
        async let canaries: [String: [String]] = withTaskGroup(of: (String, [String]).self) { group in
            for host in DNSIntegrityEvaluator.canaries.keys { group.addTask { (host, await SystemResolver.resolve(host)) } }
            var out: [String: [String]] = [:]
            for await (host, answers) in group { out[host] = answers }
            return out
        }
        async let nx = timed { await SystemResolver.resolve(DNSIntegrityEvaluator.makeNXProbeHost()) }
        async let nx2 = SystemResolver.resolve(DNSIntegrityEvaluator.makeNXProbeHost())
        async let dnssecBroken = SystemResolver.resolve("dnssec-failed.org")
        async let dnssecControl = SystemResolver.resolve("internetsociety.org")
        async let egress = SystemResolver.resolve("whoami.akamai.net")
        async let sites: [SiteCheck] = withTaskGroup(of: SiteCheck.self) { group in
            for host in CertificateHeuristics.highValueHosts.shuffled().prefix(includeSites ? 5 : 0) {
                group.addTask {
                    let t = await TLSInterceptionCheck.probe(host)
                    let verified: Bool? = t.certificateFailure ? false : (t.error == nil && t.trusted ? true : nil)
                    return SiteCheck(host: host, verified: verified)
                }
            }
            var out: [SiteCheck] = []
            for await s in group { out.append(s) }
            return out.sorted { $0.host < $1.host }
        }

        let (cf, cfMs) = await cloudflare
        let (gg, ggMs) = await google
        o.cloudflare = DNSDeepDiveEvaluator.reply(cf, milliseconds: cfMs)
        o.google = DNSDeepDiveEvaluator.reply(gg, milliseconds: ggMs)
        let local = await localBanner
        let viaCloudflare = await interceptorBanner
        o.softwareBanner = banner(local) ?? (DNSDeepDiveEvaluator.isGenuineCloudflare(o.cloudflare) ? nil : banner(viaCloudflare))
        let dohAnswers = await doh
        o.dohWorks = dohAnswers.map { !$0.isEmpty } ?? false
        o.dotReachable = await dot
        o.canariesCorrect = DNSDeepDiveEvaluator.canariesCorrect(await canaries)
        let (nxAnswers, nxMs) = await nx
        let nxAnswers2 = await nx2
        o.inventsAnswers = !nxAnswers.isEmpty || !nxAnswers2.isEmpty
        o.lookupMilliseconds = nxMs
        o.validatesDNSSEC = DNSDeepDiveEvaluator.dnssecValidation(brokenAnswers: await dnssecBroken, controlAnswers: await dnssecControl)
        o.sites = await sites

        if let ip = await egress.first {
            o.resolverEgressIP = ip
            if let knownOwner, knownOwner.ip == ip {
                o.resolverEgressOwner = knownOwner.owner
            } else {
                progress("Looking up who runs your DNS")
                o.resolverEgressOwner = await owner(of: ip, session: session)
            }
        }
        return o
    }

    // MARK: Helpers

    private static func timed<T>(_ work: @Sendable () async -> T) async -> (T, Int) {
        let start = Date()
        let value = await work()
        return (value, Int(Date().timeIntervalSince(start) * 1000))
    }

    private static func banner(_ observation: DNSTransitObservation) -> String? {
        if case .answered(rcode: 0, texts: let texts) = observation, let first = texts.first, !first.isEmpty { return first }
        return nil
    }

    /// The registered owner of an IP address, via RDAP (the official successor to WHOIS).
    private static func owner(of ip: String, session: URLSession) async -> String? {
        guard let url = URL(string: "https://rdap.org/ip/\(ip)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("application/rdap+json", forHTTPHeaderField: "Accept")
        guard let result = try? await session.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any] else { return nil }
        return DNSDeepDiveEvaluator.rdapOwner(json)
    }

    /// Whether a TCP connection opens within four seconds (used for DNS-over-TLS, port 853).
    private static func tcpReachable(host: String, port: UInt16) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let once = Once()
        return await withCheckedContinuation { continuation in
            func finish(_ ok: Bool) {
                guard once.claim() else { return }
                connection.cancel()
                continuation.resume(returning: ok)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                case .waiting: finish(false)
                default: break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + 4) { finish(false) }
        }
    }

    /// The DNS servers in the system resolver configuration (libresolv's res_getservers).
    static func configuredServers() -> [String] {
        #if canImport(resolv)
        var state = __res_9_state()
        guard res_9_ninit(&state) == 0 else { return [] }
        defer { res_9_ndestroy(&state) }
        var servers = [res_9_sockaddr_union](repeating: res_9_sockaddr_union(), count: 8)
        let count = Int(res_9_getservers(&state, &servers, Int32(servers.count)))
        var out: [String] = []
        for var server in servers.prefix(max(0, count)) {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let ok = withUnsafePointer(to: &server) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
                }
            }
            if ok {
                // Drop an IPv6 scope suffix ("fe80::1%en0").
                let address = String(cString: host).split(separator: "%").first.map(String.init) ?? ""
                if !address.isEmpty && !out.contains(address) { out.append(address) }
            }
        }
        return out
        #else
        return []
        #endif
    }
}
