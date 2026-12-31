import Foundation
import Network
import Darwin

/// Takes every measurement for the DNS deep dive (about 10 seconds), then hands them to
/// `DNSDeepDiveEvaluator`. Nothing here opens a web page; it only sends DNS questions,
/// TLS handshakes and two registry lookups.
enum DNSDeepDiveRunner {
    /// - Parameter askLocalServer: also ask the router's DNS server which software it runs.
    ///   That's a connection to the local network, which makes iOS show its Local Network
    ///   permission prompt, so only the deep dive the user starts themselves does it.
    static func run(askLocalServer: Bool = false, progress: @escaping @Sendable (String) -> Void = { _ in }) async -> DNSDeepDiveReport {
        await DNSDeepDiveEvaluator.evaluate(observe(askLocalServer: askLocalServer, progress: progress))
    }

    /// - Parameters:
    ///   - includeSites: certificate checks on banking sites (skipped by the DNS watch, because
    ///     the HTTPS interception check already does them in every scan).
    ///   - knownOwner: reuse an owner already looked up for this resolver address instead of
    ///     asking the registry again.
    static func observe(includeSites: Bool = true, askLocalServer: Bool = false, knownOwner: (ip: String, owner: String)? = nil,
                        progress: @escaping @Sendable (String) -> Void = { _ in }) async -> DNSDeepDiveObservation {
        var o = DNSDeepDiveObservation()
        let session = Probe.makeSession(timeout: 6)
        defer { session.finishTasksAndInvalidate() }

        progress("Reading your DNS settings")
        o.configuredServers = configuredServers()
        o.vpnActive = !VPNInterfaceDetector.activeTunnels(ProxyVPNCheck.interfaces()).isEmpty

        progress("Asking Cloudflare and Google directly")
        let cloudflare = Started { await timed { await UDPDNSProbe.ask(server: "1.1.1.1", name: "id.server", type: .txt, class: .chaos) } }
        let google = Started { await timed { await UDPDNSProbe.ask(server: "8.8.8.8", name: "o-o.myaddr.l.google.com", type: .txt, class: .internet) } }
        let interceptorBanner = Started { await UDPDNSProbe.ask(server: "1.1.1.1", name: "version.bind", type: .txt, class: .chaos) }
        // Only a server on the local network needs the prompt; a provider's public server doesn't.
        let firstServer = o.configuredServers.first.flatMap { server -> String? in
            let local = [.privateNetwork, .linkLocal, .carrierGradeNAT].contains(IPClassifier.classify(server))
            return local && !askLocalServer ? nil : server
        }
        let localBanner = Started { () -> DNSTransitObservation in
            guard let firstServer else { return .noResponse }
            return await UDPDNSProbe.ask(server: firstServer, name: "version.bind", type: .txt, class: .chaos)
        }
        let doh = Started { await DoHResolver.resolve("www.apple.com", session: session) }
        let dot = Started { await tcpReachable(host: "1.1.1.1", port: 853) }

        progress("Checking the answers are honest")
        let canaries = Started { () -> [String: [String]] in
            await withTaskGroup(of: (String, [String]).self) { group in
                for host in DNSIntegrityEvaluator.canaries.keys { group.addTask { (host, await SystemResolver.resolve(host)) } }
                var out: [String: [String]] = [:]
                for await (host, answers) in group { out[host] = answers }
                return out
            }
        }
        let nx = Started { await timed { await SystemResolver.resolve(DNSIntegrityEvaluator.makeNXProbeHost()) } }
        let nx2 = Started { await SystemResolver.resolve(DNSIntegrityEvaluator.makeNXProbeHost()) }
        let dnssecBroken = Started { await SystemResolver.resolve("dnssec-failed.org") }
        let dnssecControl = Started { await SystemResolver.resolve("internetsociety.org") }
        let egress = Started { await SystemResolver.resolve("whoami.akamai.net") }
        let sites = Started { () -> [SiteCheck] in
            await withTaskGroup(of: SiteCheck.self) { group in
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
        }

        let (cf, cfMs) = await cloudflare.value
        let (gg, ggMs) = await google.value
        o.cloudflare = DNSDeepDiveEvaluator.reply(cf, milliseconds: cfMs)
        o.google = DNSDeepDiveEvaluator.reply(gg, milliseconds: ggMs)
        let local = await localBanner.value
        let viaCloudflare = await interceptorBanner.value
        o.softwareBanner = banner(local) ?? (DNSDeepDiveEvaluator.isGenuineCloudflare(o.cloudflare) ? nil : banner(viaCloudflare))
        var dohAnswers = await doh.value
        // One failed request can be a slow network. Only call encrypted DNS blocked if it fails twice.
        if dohAnswers == nil { dohAnswers = await DoHResolver.resolve("www.apple.com", session: session) }
        o.dohWorks = dohAnswers.map { !$0.isEmpty } ?? false
        o.dotReachable = await dot.value
        o.canariesCorrect = DNSDeepDiveEvaluator.canariesCorrect(await canaries.value)
        let (nxAnswers, nxMs) = await nx.value
        let nxAnswers2 = await nx2.value
        o.inventsAnswers = !nxAnswers.isEmpty || !nxAnswers2.isEmpty
        o.lookupMilliseconds = nxMs
        o.validatesDNSSEC = DNSDeepDiveEvaluator.dnssecValidation(brokenAnswers: await dnssecBroken.value, controlAnswers: await dnssecControl.value)
        o.sites = await sites.value

        if let ip = await egress.value.first {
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

    /// The DNS servers in the system resolver configuration, via libresolv's res_getservers.
    /// The functions are looked up at run time (libresolv is linked in project.yml) so this
    /// never depends on whether the SDK exposes a `resolv` module to Swift. The resolver state
    /// is an opaque, zeroed buffer far larger than `struct __res_9_state`, and each server slot
    /// is a 128-byte `union res_9_sockaddr_union`.
    static func configuredServers() -> [String] {
        typealias NInit = @convention(c) (UnsafeMutableRawPointer) -> Int32
        typealias GetServers = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, Int32) -> Int32
        typealias NDestroy = @convention(c) (UnsafeMutableRawPointer) -> Void
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let initSym = dlsym(handle, "res_9_ninit"), let getSym = dlsym(handle, "res_9_getservers"),
              let destroySym = dlsym(handle, "res_9_ndestroy") else { return [] }
        let ninit = unsafeBitCast(initSym, to: NInit.self)
        let getServers = unsafeBitCast(getSym, to: GetServers.self)
        let ndestroy = unsafeBitCast(destroySym, to: NDestroy.self)

        let stateSize = 8192, slotSize = 128, slots = 8
        let state = UnsafeMutableRawPointer.allocate(byteCount: stateSize, alignment: 16)
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: slotSize * slots, alignment: 16)
        state.initializeMemory(as: UInt8.self, repeating: 0, count: stateSize)
        buffer.initializeMemory(as: UInt8.self, repeating: 0, count: slotSize * slots)
        defer { state.deallocate(); buffer.deallocate() }

        guard ninit(state) == 0 else { return [] }
        defer { ndestroy(state) }
        let count = min(Int(getServers(state, buffer, Int32(slots))), slots)
        var out: [String] = []
        for i in 0..<max(0, count) {
            let sa = (buffer + i * slotSize).assumingMemoryBound(to: sockaddr.self)
            let length = socklen_t(sa.pointee.sa_len)
            guard length > 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, length, &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            // Drop an IPv6 scope suffix ("fe80::1%en0").
            let address = String(cString: host).split(separator: "%").first.map(String.init) ?? ""
            if !address.isEmpty && !out.contains(address) { out.append(address) }
        }
        return out
    }
}
