import Foundation

/// One visible step of an investigation ("Inspecting paypa1-secure.top", "Searching the web…").
struct InvestigationStep: Identifiable, Hashable {
    enum Status: Hashable { case running, done, failed }
    let id: UUID
    var symbol: String
    var title: String
    var detail: String?
    var status: Status
}

typealias StepReporter = @Sendable (InvestigationStep) -> Void

/// A tool the AI may call. Specs are provider-neutral and translated by each engine.
struct ToolSpec {
    let name: String
    let description: String
    /// JSON Schema (object) for the arguments.
    let parameters: [String: Any]
}

/// The actions the investigator can take on its own. Every tool runs on the device;
/// none opens the suspicious link itself (that could tell a scammer the link was clicked).
final class InvestigatorToolbox: @unchecked Sendable {
    private let historySummary: @Sendable () async -> String
    private let report: StepReporter
    private let costReporter: @Sendable (Double) -> Void
    /// How deep the attacker playbook goes; set from the plan tier.
    let huntDepth: HuntDepth
    /// Hard cap so a looping model can't run unbounded scans or lookups.
    private let maxCalls: Int
    private let lock = NSLock()
    private var calls = 0
    private var lastCost: Double?
    private var lastModel: String?

    init(historySummary: @escaping @Sendable () async -> String,
         report: @escaping StepReporter,
         costReporter: @escaping @Sendable (Double) -> Void = { _ in },
         maxCalls: Int = 16,
         huntDepth: HuntDepth = .focused) {
        self.huntDepth = huntDepth
        self.historySummary = historySummary
        self.report = report
        self.costReporter = costReporter
        self.maxCalls = maxCalls
    }

    /// Running estimate of what the investigation has cost on the customer's provider account.
    func reportCost(_ usd: Double) {
        lock.withLock { lastCost = usd }
        costReporter(usd)
    }

    /// The latest estimate, read synchronously when the report is built so it can't race the
    /// main-actor update of the live readout.
    var reportedCost: Double? { lock.withLock { lastCost } }

    /// The model the provider says produced the latest reply. It can differ from the one
    /// requested (Anthropic reruns a refused request on a fallback model).
    func reportModel(_ model: String?) {
        guard let model, !model.isEmpty else { return }
        lock.withLock { lastModel = model }
    }

    var reportedModel: String? { lock.withLock { lastModel } }

    static let specs: [ToolSpec] = [
        ToolSpec(
            name: "attacker_playbook",
            description: "Think like the attacker. Returns the attack paths a criminal would most likely use against this person given the clues: the attacker's goal and moves, the traces each leaves, how to hunt for them with your other tools, and (in deeper hunts) their next moves and how they'd evade detection. Call this first.",
            parameters: [
                "type": "object",
                "properties": [
                    "focus": ["type": "string", "enum": ["message", "network", "device", "account", "all"], "description": "Where the attack most likely is"],
                    "clues": ["type": "string", "description": "Key words from the case: brands, payment methods, requests, finding names"],
                ],
                "required": ["focus", "clues"],
            ]),
        ToolSpec(
            name: "inspect_link",
            description: "Investigate a link or domain without opening it: phishing heuristics, domain registration age (RDAP), DNS answers compared with encrypted DNS, and who issued its HTTPS certificate. Use for every link, domain or email sender domain in the case.",
            parameters: [
                "type": "object",
                "properties": ["target": ["type": "string", "description": "A full link or a bare domain, e.g. https://paypa1.com/login or paypa1.com"]],
                "required": ["target"],
            ]),
        ToolSpec(
            name: "run_security_scan",
            description: "Run AI Threat Scan's detectors now and return any problems. 'network' checks for HTTPS interception, DNS spoofing, proxies and injected content; 'device' checks for jailbreak, injected code and weak protection.",
            parameters: [
                "type": "object",
                "properties": ["scope": ["type": "string", "enum": ["network", "device", "all"], "description": "What to scan"]],
                "required": ["scope"],
            ]),
        ToolSpec(
            name: "dns_deep_dive",
            description: "Deep dive into this phone's DNS on the current network: which servers it's configured to use, who actually performs lookups (resolver address and registered owner), whether Cloudflare and Google DNS can be reached directly or something answers in their place (and what software), whether encrypted DNS is blocked, and whether answers are honest (fixed-address canaries, made-up names, DNSSEC validation, certificate checks on banking sites). Use whenever a DNS finding is involved or you suspect redirection. Takes about 10 seconds.",
            parameters: [
                "type": "object",
                "properties": ["reason": ["type": "string", "description": "Why you are running it, in a few words"]],
                "required": ["reason"],
            ]),
        ToolSpec(
            name: "analyze_text",
            description: "Score a piece of text for social-engineering patterns (urgency, payment or code requests, impersonation, voice-clone scripts) using AI Threat Scan's rule engine.",
            parameters: [
                "type": "object",
                "properties": ["text": ["type": "string", "description": "The text to score"]],
                "required": ["text"],
            ]),
        ToolSpec(
            name: "get_scan_history",
            description: "Summaries of recent scans, to see whether a problem is new or recurring and when it started.",
            parameters: [
                "type": "object",
                "properties": ["limit": ["type": "integer", "description": "How many recent scans (1-10)"]],
                "required": ["limit"],
            ]),
    ]

    // MARK: Execution

    func execute(name: String, arguments: [String: Any]) async -> String {
        let allowed: Bool = lock.withLock {
            calls += 1
            return calls <= maxCalls
        }
        guard allowed else { return "Tool budget exhausted. Write your final report with what you have." }

        let step = InvestigationStep(id: UUID(), symbol: symbol(for: name), title: title(for: name, arguments), detail: nil, status: .running)
        report(step)
        let output: String
        switch name {
        case "inspect_link":
            output = await inspectLink((arguments["target"] as? String) ?? "")
        case "run_security_scan":
            output = await runScan((arguments["scope"] as? String) ?? "all")
        case "analyze_text":
            output = analyzeText((arguments["text"] as? String) ?? "")
        case "get_scan_history":
            output = await historySummary()
        case "dns_deep_dive":
            // An Ultra test: Free investigations (Apple Intelligence) use run_security_scan instead.
            output = huntDepth == .focused
                ? "The DNS deep dive is part of Ultra. Use run_security_scan with scope network for the DNS checks every plan includes."
                : await DNSDeepDiveRunner.run().aiSummary
        case "attacker_playbook":
            let focus = AttackTechnique.Surface(rawValue: (arguments["focus"] as? String) ?? "")
            output = AttackPlaybook.briefing(focus: focus, clues: (arguments["clues"] as? String) ?? "", depth: huntDepth)
        default:
            output = "Unknown tool \(name)."
        }
        var finished = step
        finished.status = .done
        finished.detail = String(output.prefix(160))
        report(finished)
        return output
    }

    /// Lets engines show server-side activity (e.g. Claude's web searches) in the same timeline.
    func reportExternal(symbol: String, title: String) {
        report(InvestigationStep(id: UUID(), symbol: symbol, title: title, detail: nil, status: .done))
    }

    private func symbol(for tool: String) -> String {
        switch tool {
        case "inspect_link": return "link.badge.plus"
        case "run_security_scan": return "waveform.path.ecg"
        case "analyze_text": return "text.magnifyingglass"
        case "get_scan_history": return "clock.arrow.circlepath"
        case "attacker_playbook": return "theatermasks"
        case "dns_deep_dive": return "signpost.right.and.left"
        default: return "wrench.and.screwdriver"
        }
    }

    private func title(for tool: String, _ args: [String: Any]) -> String {
        switch tool {
        case "inspect_link":
            let target = (args["target"] as? String) ?? "link"
            return "Inspecting \(URLThreatAnalyzer.analyze(target).host.isEmpty ? target : URLThreatAnalyzer.analyze(target).host)"
        case "run_security_scan": return "Running \((args["scope"] as? String) ?? "full") scan"
        case "analyze_text": return "Scoring text for scam patterns"
        case "get_scan_history": return "Reviewing scan history"
        case "dns_deep_dive": return "Deep dive into your DNS"
        case "attacker_playbook": return "Thinking like an attacker (\(huntDepth.name.lowercased()))"
        default: return tool
        }
    }

    // MARK: Tools

    private func inspectLink(_ target: String) async -> String {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "No target given." }
        let analysis = URLThreatAnalyzer.analyze(trimmed)
        let host = analysis.host
        guard !host.isEmpty else { return "Could not read a domain from \(trimmed)." }
        var lines = ["Domain: \(host) (registered domain: \(analysis.registrableDomain))"]

        lines.append(analysis.signals.isEmpty
                     ? "Heuristics: no red flags."
                     : "Heuristics (risk \(analysis.score)/100): " + analysis.signals.map(\.reason).joined(separator: "; "))

        if IPClassifier.isIPLiteral(host) {
            lines.append("Target is a raw IP address (\(IPClassifier.classify(host).rawValue)).")
            return lines.joined(separator: "\n")
        }

        let session = Probe.makeSession(timeout: 6)
        defer { session.finishTasksAndInvalidate() }
        let domain = analysis.registrableDomain
        let rdap = Started { await DomainRegistration.lookup(domain, session: session) }
        let system = Started { await SystemResolver.resolve(host) }
        let doh = Started { await DoHResolver.resolve(host, session: session) }
        let tls = Started { await TLSInterceptionCheck.probe(host) }

        if let reg = await rdap.value {
            lines.append(reg)
        } else {
            lines.append("Registration: not found in RDAP (unregistered, or a registry without RDAP).")
        }

        let sys = await system.value, encrypted = await doh.value
        if sys.isEmpty && (encrypted ?? []).isEmpty {
            lines.append("DNS: does not resolve (site may be down or taken offline).")
        } else {
            let bogons = sys.filter(IPClassifier.isBogon)
            lines.append("DNS: \(sys.prefix(3).joined(separator: ", "))" + (bogons.isEmpty ? "" : " — WARNING: resolves to private address \(bogons[0])"))
        }

        let cert = await tls.value
        if cert.certificateFailure {
            lines.append("HTTPS: certificate rejected by iOS (\(cert.error ?? "invalid")).")
        } else if !cert.chainSubjects.isEmpty {
            lines.append("HTTPS: valid certificate, issued by \(cert.chainSubjects.dropFirst().first ?? "unknown").")
        } else if let error = cert.error {
            lines.append("HTTPS: could not connect (\(error)).")
        }
        return lines.joined(separator: "\n")
    }

    private func runScan(_ scope: String) async -> String {
        let checks: [any SecurityCheck]
        switch scope {
        case "network": checks = ScanEngine.networkChecks
        case "device": checks = ScanEngine.deviceChecks
        default: checks = ScanEngine.networkChecks + ScanEngine.deviceChecks
        }
        let findings = await ScanEngine.execute(checks)
        let issues = findings.filter { $0.severity >= .warning }.sorted { $0.severity > $1.severity }
        if issues.isEmpty {
            return "Scan (\(scope)) found no warnings or critical issues. Passed: " + findings.filter { $0.severity == .pass }.map(\.title).joined(separator: "; ")
        }
        return "Scan (\(scope)) issues:\n" + issues.map { "- [\($0.severity.label)] \($0.title): \($0.detail.prefix(180))" }.joined(separator: "\n")
    }

    private func analyzeText(_ text: String) -> String {
        let a = MessageThreatAnalyzer.analyze(String(text.prefix(MessageScannerView.maxLength)))
        let signals = a.signals.map { "\($0.name) (+\($0.weight))" }.joined(separator: ", ")
        return "Rule engine: \(a.verdict.rawValue), risk \(a.score)/100." + (signals.isEmpty ? "" : " Signals: \(signals).")
    }
}

/// Domain age from RDAP, the registries' official successor to WHOIS. Freshly registered
/// domains are one of the strongest phishing signals.
enum DomainRegistration {
    static func lookup(_ domain: String, session: URLSession) async -> String? {
        guard !domain.isEmpty, let url = URL(string: "https://rdap.org/domain/\(domain)") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("application/rdap+json", forHTTPHeaderField: "Accept")
        guard let result = try? await session.data(for: request),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: result.0) as? [String: Any],
              let events = json["events"] as? [[String: Any]] else { return nil }

        let iso = ISO8601DateFormatter()
        func date(_ action: String) -> Date? {
            (events.first { ($0["eventAction"] as? String) == action }?["eventDate"] as? String).flatMap { raw in
                iso.date(from: raw) ?? ISO8601DateFormatter.withFractional.date(from: raw)
            }
        }
        guard let registered = date("registration") else { return "Registration: date not published." }
        let days = Int(Date().timeIntervalSince(registered) / 86_400)
        var line = "Registered \(registered.formatted(date: .abbreviated, time: .omitted)) (\(days) days ago)"
        if days < 30 { line += " — VERY NEW domain, a strong phishing signal" }
        else if days < 180 { line += " — recently registered" }
        if let registrar = (json["entities"] as? [[String: Any]])?
            .first(where: { ($0["roles"] as? [String])?.contains("registrar") == true })
            .flatMap(Self.vcardName) {
            line += ", registrar \(registrar)"
        }
        return line + "."
    }

    private static func vcardName(_ entity: [String: Any]) -> String? {
        guard let vcard = entity["vcardArray"] as? [Any], vcard.count > 1, let fields = vcard[1] as? [[Any]] else { return nil }
        return fields.first { ($0.first as? String) == "fn" }.flatMap { $0.count > 3 ? $0[3] as? String : nil }
    }
}

extension ISO8601DateFormatter {
    static let withFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

/// Every model backend implements this: run the investigation loop and return the final report text.
protocol InvestigationEngine: Sendable {
    var providerName: String { get }
    func investigate(system: String, prompt: String, toolbox: InvestigatorToolbox) async throws -> String
}

struct InvestigationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
