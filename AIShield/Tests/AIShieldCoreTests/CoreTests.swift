import XCTest
#if canImport(AIShieldCore)
@testable import AIShieldCore
#else
@testable import AIShield
#endif

final class IPClassifierTests: XCTestCase {
    func testIPv4() {
        XCTAssertEqual(IPClassifier.classify("8.8.8.8"), .publicAddress)
        XCTAssertEqual(IPClassifier.classify("10.1.2.3"), .privateNetwork)
        XCTAssertEqual(IPClassifier.classify("172.20.0.1"), .privateNetwork)
        XCTAssertEqual(IPClassifier.classify("172.32.0.1"), .publicAddress)
        XCTAssertEqual(IPClassifier.classify("192.168.1.1"), .privateNetwork)
        XCTAssertEqual(IPClassifier.classify("127.0.0.1"), .loopback)
        XCTAssertEqual(IPClassifier.classify("169.254.10.10"), .linkLocal)
        XCTAssertEqual(IPClassifier.classify("100.100.1.1"), .carrierGradeNAT)
        XCTAssertEqual(IPClassifier.classify("0.0.0.0"), .unspecified)
        XCTAssertEqual(IPClassifier.classify("256.1.1.1"), .invalid)
    }

    func testIPv6() {
        XCTAssertEqual(IPClassifier.classify("2606:4700:4700::1111"), .publicAddress)
        XCTAssertEqual(IPClassifier.classify("::1"), .loopback)
        XCTAssertEqual(IPClassifier.classify("::"), .unspecified)
        XCTAssertEqual(IPClassifier.classify("fe80::1%en0"), .linkLocal)
        XCTAssertEqual(IPClassifier.classify("fd00::5"), .privateNetwork)
        XCTAssertEqual(IPClassifier.classify("::ffff:192.168.0.1"), .privateNetwork)
        XCTAssertTrue(IPClassifier.isIPLiteral("[2001:db8::1]"))
        XCTAssertFalse(IPClassifier.isIPLiteral("apple.com"))
    }
}

final class DNSEvaluatorTests: XCTestCase {
    func testCleanNetworkPasses() {
        let f = DNSIntegrityEvaluator.evaluate(
            canaries: ["one.one.one.one": ["1.1.1.1", "2606:4700:4700:0:0:0:0:1111"], "dns.google": ["8.8.8.8"]],
            observations: [DNSObservation(host: "www.apple.com", systemAnswers: ["17.253.144.10"], dohAnswers: ["17.253.144.10"])],
            nxProbeHost: "x.com", nxProbeAnswers: [])
        XCTAssertEqual(f.count, 1)
        XCTAssertEqual(f[0].severity, .pass)
    }

    func testSpoofedCanaryIsCritical() {
        let f = DNSIntegrityEvaluator.evaluate(canaries: ["dns.google": ["203.0.114.5"]], observations: [],
                                               nxProbeHost: "x.com", nxProbeAnswers: [])
        XCTAssertEqual(f.first?.severity, .critical)
    }

    func testDNS64SynthesisIsNotSpoofing() {
        let f = DNSIntegrityEvaluator.evaluate(canaries: ["dns.google": ["64:ff9b::808:808", "64:ff9b::808:404"]],
                                               observations: [], nxProbeHost: "x.com", nxProbeAnswers: [])
        XCTAssertEqual(f.first?.severity, .pass)
    }

    func testPrivateAnswerForPublicSiteIsCritical() {
        let f = DNSIntegrityEvaluator.evaluate(
            canaries: [:],
            observations: [DNSObservation(host: "www.paypal.com", systemAnswers: ["192.168.4.1"], dohAnswers: ["151.101.1.21"])],
            nxProbeHost: "x.com", nxProbeAnswers: [])
        XCTAssertTrue(f.contains { $0.severity == .critical && $0.id.contains("bogon") })
    }

    func testNXDomainRewriteIsWarning() {
        let f = DNSIntegrityEvaluator.evaluate(canaries: [:], observations: [], nxProbeHost: "zz.com", nxProbeAnswers: ["93.1.1.1"])
        XCTAssertEqual(f.first?.severity, .warning)
    }
}

final class CertificateHeuristicsTests: XCTestCase {
    /// The confirmation pass must re-test the sampled sites the first pass flagged, not draw a
    /// new random sample (seen on a real iPhone behind mitmproxy: every sampled site came out
    /// "not seen on re-test" because it was never re-tested).
    /// Behind a trusted mitmproxy root, iOS still rejected www.apple.com. The finding now names
    /// the issuer and explains why, so it doesn't read as a contradiction.
    func testRejectedCertificateNamesItsIssuer() {
        let obs = TLSObservation(host: "www.apple.com", chainSubjects: ["www.apple.com", "mitmproxy"], trusted: false,
                                 error: "The certificate for this server is invalid.", certificateFailure: true)
        let f = CertificateHeuristics.evaluate([obs]).first { $0.id.hasSuffix("rejected.www.apple.com") }
        XCTAssertTrue(f?.detail.contains("issued by \"mitmproxy\", an interception proxy") == true)
        XCTAssertFalse(f?.detail.contains("..") == true)
        let unknown = TLSObservation(host: "www.chase.com", chainSubjects: [], trusted: false, error: "x", certificateFailure: true)
        XCTAssertEqual(CertificateHeuristics.rejectedIssuerNote(unknown), "")
    }

    func testConfirmationRetestsTheFlaggedSampledSites() {
        let sampled = CertificateHeuristics.highValueHosts.filter { !CertificateHeuristics.baselineHosts.contains($0) }.prefix(2)
        let first = sampled.map { Finding(id: "network.tls.intercepted.\($0)", category: .network, title: "t", detail: "d", severity: .critical) }
        let hosts = CertificateHeuristics.hostsToConfirm(first)
        for host in sampled { XCTAssertTrue(hosts.contains(host)) }
        for host in CertificateHeuristics.baselineHosts { XCTAssertTrue(hosts.contains(host)) }
        XCTAssertEqual(Set(hosts).count, hosts.count)
        XCTAssertEqual(CertificateHeuristics.hostsToConfirm([]), CertificateHeuristics.baselineHosts)
    }

    func testNormalChainPasses() {
        let obs = TLSObservation(host: "www.google.com", chainSubjects: ["www.google.com", "WR2", "GTS Root R1"],
                                 trusted: true, error: nil, certificateFailure: false)
        XCTAssertEqual(CertificateHeuristics.evaluate([obs]).first?.severity, .pass)
    }

    func testMitmproxyIsCritical() {
        let obs = TLSObservation(host: "www.apple.com", chainSubjects: ["www.apple.com", "mitmproxy"],
                                 trusted: true, error: nil, certificateFailure: false)
        XCTAssertEqual(CertificateHeuristics.evaluate([obs]).first?.severity, .critical)
    }

    func testUnknownCAIsWarning() {
        let obs = TLSObservation(host: "github.com", chainSubjects: ["github.com", "Totally Legit Root CA"],
                                 trusted: true, error: nil, certificateFailure: false)
        XCTAssertEqual(CertificateHeuristics.evaluate([obs]).first?.severity, .warning)
    }

    func testRejectedCertificateIsCritical() {
        let obs = TLSObservation(host: "github.com", chainSubjects: [], trusted: false,
                                 error: "untrusted", certificateFailure: true)
        XCTAssertEqual(CertificateHeuristics.evaluate([obs]).first?.severity, .critical)
    }

    func testOfflineIsInfo() {
        let obs = TLSObservation(host: "github.com", chainSubjects: [], trusted: false,
                                 error: "offline", certificateFailure: false)
        XCTAssertEqual(CertificateHeuristics.evaluate([obs]).first?.severity, .info)
    }
}

final class URLAnalyzerTests: XCTestCase {
    func testLegitimateDomainsAreClean() {
        for url in ["https://www.apple.com/iphone", "https://appleid.apple.com", "https://www.icloud.com",
                    "https://www.paypal.com/signin", "https://outlook.live.com", "https://www.amazon.co.uk"] {
            XCTAssertFalse(URLThreatAnalyzer.analyze(url).isSuspicious, url)
        }
    }

    func testImpersonationIsFlagged() {
        for url in ["https://paypal.secure-login.net/verify", "http://apple-id-verify.com", "https://paypa1.com",
                    "https://appleid-support.top/login", "https://arnazon.com", "http://192.168.0.5/login",
                    "https://xn--pple-43d.com", "https://www.google.com@evil.example"] {
            XCTAssertTrue(URLThreatAnalyzer.analyze(url).isSuspicious, url)
        }
    }

    func testNoFalsePositiveOnContainedWord() {
        XCTAssertFalse(URLThreatAnalyzer.analyze("https://pineapple.com").isSuspicious)
    }

    func testRegistrableDomain() {
        XCTAssertEqual(URLThreatAnalyzer.registrableDomain(of: "a.b.example.co.uk"), "example.co.uk")
        XCTAssertEqual(URLThreatAnalyzer.registrableDomain(of: "login.paypal.com"), "paypal.com")
    }

    func testExtraction() {
        let urls = URLThreatAnalyzer.extractURLs(from: "Go to https://bit.ly/abc, or www.example.com. Email me at bob@example.com")
        XCTAssertEqual(urls, ["https://bit.ly/abc", "www.example.com"])
    }
}

final class MessageAnalyzerTests: XCTestCase {
    func testVoiceCloneScriptIsScam() {
        let a = MessageThreatAnalyzer.analyze("Hi mom, it's me. I lost my phone, this is my new number. I'm in trouble and need $500 in gift cards urgently. Please don't tell dad.")
        XCTAssertEqual(a.verdict, .likelyScam)
        XCTAssertTrue(a.signals.contains { $0.name.contains("Family emergency") })
    }

    func testBankPhishIsScam() {
        let a = MessageThreatAnalyzer.analyze("Chase Fraud Department: unusual activity detected. Your account will be suspended within 24 hours. Verify your account at https://chase-secure-verify.top/login")
        XCTAssertEqual(a.verdict, .likelyScam)
        XCTAssertEqual(a.links.count, 1)
        XCTAssertTrue(a.links[0].isSuspicious)
    }

    func testCodeTheftIsFlagged() {
        let a = MessageThreatAnalyzer.analyze("This is Apple Support. Read me the code we just sent so we can secure your Apple ID right now.")
        XCTAssertEqual(a.verdict, .likelyScam)
    }

    func testOrdinaryMessageIsSafe() {
        let a = MessageThreatAnalyzer.analyze("Hey, are we still on for dinner Thursday? I booked a table for 7. The groups chat has the address.")
        XCTAssertEqual(a.verdict, .likelySafe)
    }

    func testWordBoundaries() {
        XCTAssertFalse(MessageThreatAnalyzer.containsPhrase(" i made a purchase ", "chase"))
        XCTAssertFalse(MessageThreatAnalyzer.containsPhrase(" the groups ", "ups"))
        XCTAssertTrue(MessageThreatAnalyzer.containsPhrase(" sent via ups today ", "ups"))
    }
}

final class AssessmentTests: XCTestCase {
    func testLevels() {
        let pass = Finding(id: "a", category: .network, title: "", detail: "", severity: .pass)
        let warn = Finding(id: "b", category: .network, title: "", detail: "", severity: .warning)
        let crit = Finding(id: "c", category: .device, title: "", detail: "", severity: .critical)
        let info = Finding(id: "d", category: .device, title: "", detail: "", severity: .info)
        XCTAssertEqual(ThreatAssessment.assess([pass, info]).level, .secure)
        XCTAssertEqual(ThreatAssessment.assess([pass, info]).protectionScore, 100)
        XCTAssertEqual(ThreatAssessment.assess([pass, warn]).level, .elevated)
        XCTAssertEqual(ThreatAssessment.assess([warn, crit]).level, .underAttack)
        XCTAssertEqual(ScanReport(kind: .full, findings: [pass, crit, warn]).findings.first?.severity, .critical)
    }
}

final class EdgeCaseTests: XCTestCase {
    func testEmptyAndWhitespaceMessages() {
        XCTAssertEqual(MessageThreatAnalyzer.analyze("").verdict, .likelySafe)
        XCTAssertEqual(MessageThreatAnalyzer.analyze("   \n\t ").score, 0)
    }

    func testUnicodeAndEmojiDoNotCrash() {
        let a = MessageThreatAnalyzer.analyze("🚨 URGENT 🚨 Ваш аккаунт заблокирован — send your verification code now 🙏 https://аpple.com")
        XCTAssertGreaterThan(a.score, 0)
    }

    func testCurlyApostrophesAreNormalized() {
        let a = MessageThreatAnalyzer.analyze("Hi mom it\u{2019}s me, don\u{2019}t tell dad")
        XCTAssertTrue(a.signals.contains { $0.name.contains("Family emergency") })
    }

    func testMalformedURLsDoNotCrash() {
        for raw in ["https://", "http://:80", "https://[::1", "https://exa mple.com", "www.", "https://a..b.com", "https://%%%"] {
            _ = URLThreatAnalyzer.analyze(raw)
        }
    }

    func testIPv6EdgeCases() {
        XCTAssertNil(IPClassifier.parseIPv6("1::2::3"))
        XCTAssertNil(IPClassifier.parseIPv6("12345::1"))
        XCTAssertNil(IPClassifier.parseIPv6("1:2:3:4:5:6:7:8:9"))
        XCTAssertEqual(DNSIntegrityEvaluator.normalize("2001:4860:4860:0:0:0:0:8888"), "2001:4860:4860::8888")
    }

    func testNXProbeHostIsRandomAndValid() {
        let a = DNSIntegrityEvaluator.makeNXProbeHost(), b = DNSIntegrityEvaluator.makeNXProbeHost()
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(a.hasSuffix(".com"))
        XCTAssertLessThanOrEqual(a.split(separator: ".")[0].count, 63) // DNS label limit
    }
}

final class PerformanceTests: XCTestCase {
    /// The scanner caps input at 20,000 characters; analysis of that must stay interactive.
    func testLargeMessageAnalysisIsFast() {
        let chunk = "Dear customer, kindly verify your account at https://paypa1-secure.top/login within 24 hours. "
        let text = String(String(repeating: chunk, count: 220).prefix(20_000))
        let start = Date()
        let a = MessageThreatAnalyzer.analyze(text)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(a.verdict, .likelyScam)
        XCTAssertLessThan(elapsed, 0.5, "analysis took \(elapsed)s")
    }
}

final class ScanSummaryTests: XCTestCase {
    private func f(_ id: String, _ cat: FindingCategory, _ sev: Severity, rec: String? = nil) -> Finding {
        Finding(id: id, category: cat, title: id, detail: "detail", severity: sev, recommendation: rec)
    }

    func testCleanScanReassures() {
        let r = ScanReport(kind: .full, findings: [
            f("network.tls", .network, .pass), f("network.dns", .network, .pass), f("network.proxy", .network, .pass),
            f("network.http", .network, .pass), f("network.path", .network, .pass), f("device.integrity", .device, .pass),
            f("device.passcode", .device, .pass), f("device.os", .device, .pass), f("device.profiles", .device, .info, rec: "Review profiles"),
        ])
        let s = ScanSummaryBuilder.build(r)
        XCTAssertEqual(s.tone, .reassuring)
        XCTAssertEqual(s.checksRun, 8)
        XCTAssertTrue(s.actions.isEmpty)
        XCTAssertTrue(s.tips.contains("Review profiles"))
        XCTAssertTrue(s.explanation.contains("private") && s.explanation.contains("tampering"))
    }

    func testNetworkAttackExplainsAndGivesSteps() {
        let r = ScanReport(kind: .full, findings: [
            f("network.tls.intercepted.github.com", .network, .critical, rec: "Remove profiles"),
            f("device.passcode", .device, .pass),
        ])
        let s = ScanSummaryBuilder.build(r)
        XCTAssertEqual(s.tone, .alarm)
        XCTAssertTrue(s.actions.first?.contains("passwords") == true)
        XCTAssertTrue(s.actions.contains("Remove profiles"))
        XCTAssertFalse(s.innocentExplanations.isEmpty) // work-device explanation
        XCTAssertEqual(s.checked.first { $0.name == "HTTPS interception" }?.outcome, .critical)
    }

    func testWarningsAreNotAlarming() {
        let r = ScanReport(kind: .full, findings: [f("network.proxy.http", .network, .warning, rec: "Remove proxy")])
        let s = ScanSummaryBuilder.build(r)
        XCTAssertEqual(s.tone, .attention)
        XCTAssertTrue(s.headline.hasPrefix("No attack found"))
        XCTAssertEqual(s.actions, ["Remove proxy"])
    }

    func testNetworkOnlyScanMarksDeviceChecksNotRun() {
        let r = ScanReport(kind: .network, findings: [f("network.tls", .network, .pass)])
        let s = ScanSummaryBuilder.build(r)
        XCTAssertNil(s.checked.first { $0.name == "Passcode" }?.outcome)
        XCTAssertTrue(s.explanation.contains("connection is private"))
        XCTAssertFalse(s.explanation.contains("tampering"))
    }

    func testPaidChecksAreListedFirstWithTheirPlan() {
        var r = ScanReport(kind: .full, findings: [
            f("network.tls", .network, .pass), f("network.dns", .network, .pass),
            f("network.watched.bank.example", .network, .pass), f("device.passcode", .device, .pass),
        ])
        r.planTier = .max
        let s = ScanSummaryBuilder.build(r)
        let ordered = s.checkedByTier
        XCTAssertEqual(ordered.first?.name, "Watched sites")
        XCTAssertEqual(ordered.first?.tier, .max)
        XCTAssertEqual(ordered[1].name, "Full banking sweep")
        XCTAssertEqual(ordered[1].tier, .ultra)
        XCTAssertEqual(ordered[1].outcome, .pass)
        // Free checks follow, in their usual order.
        XCTAssertEqual(ordered[2].name, "HTTPS interception")
        XCTAssertTrue(ordered.dropFirst(2).allSatisfy { $0.tier == .free })
        XCTAssertEqual(s.checksRun, 5)
        XCTAssertTrue(s.explanation.contains("We ran 5 checks"))
    }

    func testFreeScanHasNoPaidChecks() {
        var r = ScanReport(kind: .full, findings: [f("network.tls", .network, .pass)])
        r.planTier = .free
        let s = ScanSummaryBuilder.build(r)
        XCTAssertFalse(s.checked.contains { $0.tier > .free })
        XCTAssertFalse(s.checked.contains { $0.name == "Full banking sweep" })
        // Reports saved before the plan was recorded behave like Free.
        XCTAssertNil(ScanReport(kind: .full, findings: []).planTier)
    }

    func testPlanSurvivesTheVPNAnswer() {
        var r = ScanReport(kind: .full, findings: [f("network.tls", .network, .pass)])
        r.planTier = .ultra
        XCTAssertEqual(r.applyingVPNAnswer(.mine).planTier, .ultra)
    }
}

final class AttackPlaybookTests: XCTestCase {
    func testTechniquesAreCompleteAndUnique() {
        let ids = AttackPlaybook.techniques.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
        for t in AttackPlaybook.techniques {
            XCTAssertFalse(t.moves.isEmpty || t.traces.isEmpty || t.hunt.isEmpty || t.nextMoves.isEmpty || t.evasion.isEmpty, t.id)
        }
        for surface in AttackTechnique.Surface.allCases {
            XCTAssertTrue(AttackPlaybook.techniques.contains { $0.surface == surface }, "\(surface)")
        }
    }

    func testDeeperHuntsCoverMorePaths() {
        let clues = "gift card urgent new number"
        let sizes = HuntDepth.allCases.map { AttackPlaybook.relevant(focus: .message, clues: clues, depth: $0).count }
        XCTAssertEqual(sizes, sizes.sorted())
        XCTAssertLessThan(sizes[0], sizes[2])
        XCTAssertEqual(sizes[2], AttackPlaybook.techniques.count)
    }

    func testCluesRankTheMatchingTechniqueFirst() {
        let top = AttackPlaybook.relevant(focus: .message, clues: "Hi mom new number, need gift card, don't tell dad", depth: .focused)
        XCTAssertEqual(top.first?.id, "voice-clone-emergency")
        let net = AttackPlaybook.relevant(focus: .network, clues: "network.tls certificate", depth: .focused)
        XCTAssertEqual(net.first?.id, "tls-interception")
    }

    /// A message-focused hunt that also mentions a profile must still look at the device.
    func testEveryCluedSurfaceStaysRepresented() {
        let picked = AttackPlaybook.relevant(focus: .message, clues: "verify your account login, install this vpn profile", depth: .focused)
        XCTAssertTrue(picked.contains { $0.surface == .message })
        XCTAssertTrue(picked.contains { $0.surface == .device })
        XCTAssertEqual(picked.count, HuntDepth.focused.playbookSize)
    }

    func testShortCluesMatchWholeWordsOnly() {
        let picked = AttackPlaybook.relevant(focus: nil, clues: "similar groups shopping", depth: .focused)
        XCTAssertFalse(picked.prefix(1).contains { $0.id == "sim-swap-takeover" || $0.id == "impersonation-support" })
        let ups = AttackPlaybook.relevant(focus: nil, clues: "UPS parcel refund", depth: .focused)
        XCTAssertEqual(ups.first?.id, "impersonation-support")
    }

    func testBriefingDetailGrowsWithDepth() {
        let focused = AttackPlaybook.briefing(focus: nil, clues: "", depth: .focused)
        let deep = AttackPlaybook.briefing(focus: nil, clues: "", depth: .deep)
        let max = AttackPlaybook.briefing(focus: nil, clues: "", depth: .exhaustive)
        XCTAssertFalse(focused.contains("they next:"))
        XCTAssertTrue(deep.contains("they next:"))
        XCTAssertFalse(deep.contains("evade"))
        XCTAssertTrue(max.contains("evade"))
    }
}

final class HardenedTLSTests: XCTestCase {
    private func obs(_ host: String, _ chain: [String], ct: Bool? = true, days: Int? = 90) -> TLSObservation {
        TLSObservation(host: host, chainSubjects: chain, trusted: true, error: nil, certificateFailure: false,
                       certificateTransparency: ct, leafValidityDays: days)
    }

    /// GitHub's real chain after its Dec 2026 move to Let's Encrypt, as seen on a tester's iPhone.
    private let githubLetsEncrypt = ["github.com", "YE2", "Root YE", "ISRG Root X2"]

    /// A logged certificate from a public authority is the site's own change: noted, not warned.
    func testLoggedSwitchToPublicAuthorityIsInfo() {
        let f = CertificateHeuristics.evaluate([obs("github.com", githubLetsEncrypt)])
        XCTAssertEqual(f.map(\.id), ["network.tls.changedca.github.com"])
        XCTAssertEqual(f.first?.severity, .info)
        XCTAssertTrue(f.first?.detail.contains("Certificate Transparency") == true)
    }

    /// Without CT confirmation the same chain still warns: better safe than sorry.
    func testUnconfirmedSwitchStillWarns() {
        for ct in [nil, false] as [Bool?] {
            let f = CertificateHeuristics.evaluate([obs("github.com", githubLetsEncrypt, ct: ct)])
            XCTAssertTrue(f.contains { $0.id == "network.tls.unexpected.github.com" && $0.severity == .warning }, "ct: \(String(describing: ct))")
        }
    }

    /// A private root never counts as a public authority, logged flag or not.
    func testPrivateRootStillWarnsEvenIfFlaggedLogged() {
        let f = CertificateHeuristics.evaluate([obs("github.com", ["github.com", "Totally Legit Root CA"])])
        XCTAssertTrue(f.contains { $0.id == "network.tls.unexpected.github.com" && $0.severity == .warning })
    }

    /// "This change is expected" excuses that site with that root only.
    func testAcceptedRootIsExcusedOnlyForThatRoot() {
        let accepted = ["github.com": "ISRG Root X2"]
        let same = CertificateHeuristics.evaluate([obs("github.com", githubLetsEncrypt, ct: false)], accepted: accepted)
        XCTAssertEqual(same.map(\.severity), [.pass])
        let other = CertificateHeuristics.evaluate([obs("github.com", ["github.com", "Corp Inspection CA", "Corp Root"], ct: false)], accepted: accepted)
        XCTAssertTrue(other.contains { $0.id == "network.tls.unexpected.github.com" && $0.severity == .warning })
        let otherSite = CertificateHeuristics.evaluate([obs("www.apple.com", ["www.apple.com", "YE2", "ISRG Root X2"], ct: false)], accepted: accepted)
        XCTAssertTrue(otherSite.contains { $0.id == "network.tls.unexpected.www.apple.com" })
    }

    /// Acceptance can't hide interception: an unlogged certificate is still critical.
    func testAcceptedRootDoesNotHideUnloggedCertificate() {
        let f = CertificateHeuristics.evaluate([
            obs("www.google.com", ["www.google.com", "WR2", "GTS Root R1"]),
            obs("github.com", githubLetsEncrypt, ct: false),
        ], accepted: ["github.com": "ISRG Root X2"])
        XCTAssertTrue(f.contains { $0.id == "network.tls.unlogged.github.com" && $0.severity == .critical })
    }

    func testLongLivedCertificateIsForged() {
        let f = CertificateHeuristics.evaluate([obs("www.chase.com", ["www.chase.com", "DigiCert EV RSA CA G2"], days: 825)])
        XCTAssertEqual(f.first?.severity, .critical)
        XCTAssertTrue(f.first?.id.contains("validity") == true)
    }

    func testMaximumPublicLifetimeIsAccepted() {
        let f = CertificateHeuristics.evaluate([obs("www.chase.com", ["www.chase.com", "DigiCert EV RSA CA G2"], days: 398)])
        XCTAssertEqual(f.first?.severity, .pass)
    }

    /// Selective interception: one bank's certificate is unlogged while others are logged.
    func testUnloggedCertificateAmongLoggedOnesIsCritical() {
        let f = CertificateHeuristics.evaluate([
            obs("www.google.com", ["www.google.com", "WR2", "GTS Root R1"]),
            obs("github.com", ["github.com", "Sectigo ECC Domain Validation Secure Server CA"]),
            obs("www.paypal.com", ["www.paypal.com", "DigiCert Global G2 TLS RSA SHA256 2020 CA1"], ct: false),
        ])
        XCTAssertTrue(f.contains { $0.id == "network.tls.unlogged.www.paypal.com" && $0.severity == .critical })
    }

    /// If the CT flag is unavailable everywhere, it must never cause an alarm on its own.
    func testCTUnavailableEverywhereIsNotAnAlarm() {
        let f = CertificateHeuristics.evaluate([
            obs("www.google.com", ["www.google.com", "WR2", "GTS Root R1"], ct: false),
            obs("github.com", ["github.com", "Sectigo ECC Domain Validation Secure Server CA"], ct: false),
        ])
        XCTAssertEqual(f.map(\.severity), [.pass])
    }

    func testOnePrivateIssuerForUnrelatedCompaniesIsCritical() {
        let ca = "Network Security Gateway CA"
        let f = CertificateHeuristics.evaluate([
            obs("www.chase.com", ["www.chase.com", ca], ct: nil, days: nil),
            obs("www.coinbase.com", ["www.coinbase.com", ca], ct: nil, days: nil),
            obs("signal.org", ["signal.org", ca], ct: nil, days: nil),
        ])
        XCTAssertTrue(f.contains { $0.id == "network.tls.sameissuer" && $0.severity == .critical })
    }

    /// Microsoft's own domains, and unrelated banks on DigiCert, legitimately share issuers.
    func testSharedPublicIssuersAreNormal() {
        let ms = "Microsoft Azure RSA TLS Issuing CA 04"
        let dc = "DigiCert Global G2 TLS RSA SHA256 2020 CA1"
        let le = "R11"
        let f = CertificateHeuristics.evaluate([
            obs("login.microsoftonline.com", ["login.microsoftonline.com", ms]),
            obs("outlook.live.com", ["outlook.live.com", ms]),
            obs("www.microsoft.com", ["www.microsoft.com", ms]),
            obs("www.chase.com", ["www.chase.com", dc]),
            obs("www.paypal.com", ["www.paypal.com", dc]),
            obs("www.citi.com", ["www.citi.com", dc]),
            obs("signal.org", ["signal.org", le]),
            obs("web.whatsapp.com", ["web.whatsapp.com", le]),
            obs("www.binance.com", ["www.binance.com", le]),
        ])
        XCTAssertFalse(f.contains { $0.severity >= .warning }, "\(f.map(\.title))")
    }

    func testProbeListAlwaysIncludesBaselineAndSamplesHighValueSites() {
        let hosts = CertificateHeuristics.probeHosts(sample: 6)
        XCTAssertTrue(Set(CertificateHeuristics.baselineHosts).isSubset(of: Set(hosts)))
        XCTAssertEqual(hosts.count, CertificateHeuristics.baselineHosts.count + 6)
        XCTAssertEqual(Set(hosts).count, hosts.count)
    }

    func testCompanyGrouping() {
        XCTAssertEqual(CertificateHeuristics.company("appleid.apple.com"), CertificateHeuristics.company("www.icloud.com"))
        XCTAssertNotEqual(CertificateHeuristics.company("www.chase.com"), CertificateHeuristics.company("www.citi.com"))
    }
}

final class TLSTerminationTests: XCTestCase {
    let trace = "fl=123\nip=203.0.113.9\nhttp=http/2\ntls=TLSv1.3\nsni=plaintext\nwarp=off\ngateway=off\n"

    func testParseTrace() {
        let t = TLSTerminationEvaluator.parseTrace(trace)
        XCTAssertEqual(t["tls"], "TLSv1.3")
        XCTAssertEqual(t["http"], "http/2")
    }

    func testMatchingEndsPass() {
        let o = TraceObservation(target: "1.1.1.1", clientTLS: "TLSv1.3", clientProtocol: "h2",
                                 trace: TLSTerminationEvaluator.parseTrace(trace))
        XCTAssertEqual(TLSTerminationEvaluator.evaluate([o]).map(\.severity), [.pass])
    }

    func testRelayedConnectionIsCritical() {
        let relayed = TLSTerminationEvaluator.parseTrace(trace.replacingOccurrences(of: "http=http/2", with: "http=http/1.1"))
        let o = TraceObservation(target: "1.1.1.1", clientTLS: "TLSv1.3", clientProtocol: "h2", trace: relayed)
        XCTAssertEqual(TLSTerminationEvaluator.evaluate([o]).first?.severity, .critical)
    }

    func testDowngradeIsWarning() {
        let t = TLSTerminationEvaluator.parseTrace(trace.replacingOccurrences(of: "TLSv1.3", with: "TLSv1.2"))
        let o = TraceObservation(target: "1.1.1.1", clientTLS: "TLSv1.2", clientProtocol: "h2", trace: t)
        XCTAssertEqual(TLSTerminationEvaluator.evaluate([o]).first?.severity, .warning)
    }

    func testUnreachableIsInfo() {
        let o = TraceObservation(target: "1.1.1.1", trace: [:], error: "offline")
        XCTAssertEqual(TLSTerminationEvaluator.evaluate([o]).map(\.severity), [.info])
    }
}

final class DNSWireTests: XCTestCase {
    func testQueryEncoding() {
        let q = DNSWire.query(id: 0x1234, name: "id.server", type: .txt, class: .chaos)
        XCTAssertEqual(Array(q.prefix(4)), [0x12, 0x34, 0x01, 0x00])
        XCTAssertEqual(Array(q[12...]), [2, 0x69, 0x64, 6, 0x73, 0x65, 0x72, 0x76, 0x65, 0x72, 0, 0x00, 0x10, 0x00, 0x03])
    }

    func testParsesCompressedTXTAnswer() {
        var r: [UInt8] = [0x12, 0x34, 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0]
        r += [2, 0x69, 0x64, 6, 0x73, 0x65, 0x72, 0x76, 0x65, 0x72, 0, 0x00, 0x10, 0x00, 0x03]
        r += [0xC0, 0x0C, 0x00, 0x10, 0x00, 0x03, 0, 0, 0, 0, 0x00, 0x04, 3, 0x53, 0x4A, 0x43] // "SJC"
        let p = DNSWire.parse(r)
        XCTAssertEqual(p?.id, 0x1234)
        XCTAssertEqual(p?.isResponse, true)
        XCTAssertEqual(p?.answers.first?.text, "SJC")
    }

    func testRejectsTruncatedPackets() {
        XCTAssertNil(DNSWire.parse([0x12, 0x34, 0x81]))
        let truncated: [UInt8] = [0x12, 0x34, 0x81, 0x80, 0, 1, 0, 1, 0, 0, 0, 0, 2, 0x69]
        XCTAssertNil(DNSWire.parse(truncated))
    }

    func testTransitEvaluation() {
        XCTAssertNil(DNSIntegrityEvaluator.evaluateTransit([.answered(rcode: 0, texts: ["FRA"]), .noResponse]))
        XCTAssertEqual(DNSIntegrityEvaluator.evaluateTransit([.answered(rcode: 0, texts: ["dnsmasq-2.90"])])?.severity, .warning)
        XCTAssertEqual(DNSIntegrityEvaluator.evaluateTransit([.answered(rcode: 5, texts: [])])?.severity, .warning)
        XCTAssertEqual(DNSIntegrityEvaluator.evaluateTransit([.noResponse, .noResponse])?.severity, .info)
    }

    /// Regression: with no VPN, a home router or ISP that answers DNS itself (honestly) was
    /// reported as "DNS requests are being intercepted". It's context, not an attack.
    func testHonestInterceptionIsInformational() {
        let f = DNSIntegrityEvaluator.evaluate(canaries: ["dns.google": ["8.8.8.8"]], observations: [],
                                               nxProbeHost: "x.com", nxProbeAnswers: [],
                                               transit: [.answered(rcode: 0, texts: ["dnsmasq-2.89"])])
        let transit = f.first { $0.id == "network.dns.transit" }
        XCTAssertEqual(transit?.severity, .info)
        XCTAssertEqual(transit?.title, "This network answers DNS itself")
        XCTAssertTrue(transit?.detail.contains("dnsmasq-2.89") == true)
        XCTAssertEqual(ThreatAssessment.assess(f).level, .secure)
    }

    /// Interception together with a lying resolver stays a warning (and the lie is reported).
    func testInterceptionWithTamperingStaysAWarning() {
        let f = DNSIntegrityEvaluator.evaluate(canaries: [:], observations: [], nxProbeHost: "zz.com",
                                               nxProbeAnswers: ["93.1.1.1"],
                                               transit: [.answered(rcode: 0, texts: ["evil"])])
        XCTAssertEqual(f.first { $0.id == "network.dns.transit" }?.severity, .warning)
        XCTAssertEqual(f.first { $0.id == "network.dns.nxdomain" }?.severity, .warning)
    }

    func testTransitInterceptionDoesNotHidePassForOtherDNSChecks() {
        let f = DNSIntegrityEvaluator.evaluate(canaries: [:], observations: [], nxProbeHost: "x.com", nxProbeAnswers: [],
                                               transit: [.noResponse])
        XCTAssertTrue(f.contains { $0.severity == .pass })
    }
}

final class FindingConfirmationTests: XCTestCase {
    private func f(_ id: String, _ s: Severity) -> Finding {
        Finding(id: id, category: .network, title: "T", detail: "D.", severity: s)
    }

    func testReproducedCriticalStaysCritical() {
        let out = FindingConfirmation.reconcile(first: [f("a", .critical)], second: [f("a", .critical)])
        XCTAssertEqual(out.map(\.severity), [.critical])
        XCTAssertTrue(out[0].detail.contains("Confirmed"))
    }

    func testOneOffCriticalIsDowngraded() {
        let out = FindingConfirmation.reconcile(first: [f("a", .critical)], second: [f("pass", .pass)])
        XCTAssertEqual(out.map(\.severity), [.warning])
        XCTAssertTrue(out[0].title.hasPrefix("Possible"))
    }

    func testNonCriticalFindingsPassThrough() {
        let out = FindingConfirmation.reconcile(first: [f("w", .warning), f("i", .info)], second: [])
        XCTAssertEqual(out.map(\.severity), [.warning, .info])
    }
}

/// Regression: ExpressVPN (and other VPNs that force their own DNS) caused a
/// "DNS requests are being intercepted" warning. See docs/bug-reports/BR-001.
final class VPNContextTests: XCTestCase {
    private func f(_ id: String, _ s: Severity) -> Finding {
        Finding(id: id, category: .network, title: "DNS requests are being intercepted", detail: "D.", severity: s)
    }
    private var vpnScan: ScanReport {
        ScanReport(kind: .full, findings: [f("network.dns.transit", .warning), f("network.vpn", .info), f("network.tls", .pass)])
    }

    func testAsksWhenAVPNCouldExplainAFinding() {
        XCTAssertTrue(VPNContext.shouldAsk(vpnScan))
        XCTAssertFalse(VPNContext.shouldAsk(ScanReport(kind: .full, findings: [f("network.tls", .pass)])))
    }

    func testOwnVPNMakesDNSInterceptionExpected() {
        let r = vpnScan.applyingVPNAnswer(.mine)
        XCTAssertEqual(r.assessment.level, .secure)
        XCTAssertEqual(r.findings.first { $0.id == "network.dns.transit" }?.severity, .info)
        XCTAssertTrue(r.findings.contains { $0.title.hasPrefix("Expected with your VPN") })
        XCTAssertFalse(VPNContext.shouldAsk(r))
    }

    func testReportIdentityIsPreserved() {
        let original = vpnScan
        let r = original.applyingVPNAnswer(.mine)
        XCTAssertEqual(r.id, original.id)
        XCTAssertEqual(r.date, original.date)
        XCTAssertEqual(r.vpnAnswer, .mine)
    }

    /// A trusted VPN must never excuse forged certificates or rewritten DNS canaries.
    func testOwnVPNNeverExplainsRealAttacks() {
        let r = ScanReport(kind: .full, findings: [
            f("network.tls.validity.www.chase.com", .critical),
            f("network.dns.canary.dns.google", .critical),
            f("network.dns.bogon.www.paypal.com", .critical),
            f("network.vpn", .info),
        ]).applyingVPNAnswer(.mine)
        XCTAssertEqual(r.assessment.criticalCount, 3)
    }

    func testUnknownVPNBecomesAWarning() {
        let r = vpnScan.applyingVPNAnswer(.notMine)
        XCTAssertEqual(r.findings.first { $0.id == "network.vpn" }?.severity, .warning)
        XCTAssertEqual(r.findings.first { $0.id == "network.dns.transit" }?.severity, .warning)
    }

    func testNotSureChangesNoSeverity() {
        let r = vpnScan.applyingVPNAnswer(.notSure)
        XCTAssertEqual(r.findings.map(\.severity), vpnScan.findings.map(\.severity))
        XCTAssertFalse(VPNContext.shouldAsk(r))
    }

    func testSummaryMentionsVPNAsInnocentExplanation() {
        let s = ScanSummaryBuilder.build(vpnScan)
        XCTAssertTrue(s.innocentExplanations.contains { $0.contains("VPN") })
    }

    /// Users must be told how to tell a VPN from a hostile network (turn it off, rescan).
    func testFindingsTeachTheVPNSelfTest() {
        let transit = DNSIntegrityEvaluator.evaluateTransit([.answered(rcode: 0, texts: ["x"])])
        XCTAssertTrue(transit?.recommendation?.contains("Turn your VPN off and scan again") == true)
        XCTAssertTrue(transit?.recommendation?.contains("VPN & Device Management") == true)
        let unsure = vpnScan.applyingVPNAnswer(.notSure)
        XCTAssertTrue(unsure.findings.first { $0.id == "network.dns.transit" }?.recommendation?.contains("Turn your VPN off") == true)
        XCTAssertTrue(ScanSummaryBuilder.build(vpnScan).innocentExplanations.contains { $0.contains("turn your VPN off") })
    }

    /// "It's mine" was given while ExpressVPN was on. With no tunnel, the same DNS interception
    /// is the network's doing and must keep its severity, and the question isn't asked at all.
    func testOwnVPNAnswerNeedsALiveTunnel() {
        let noTunnel = ScanReport(kind: .full, findings: [f("network.dns.transit", .warning), f("network.tls", .pass)])
        XCTAssertFalse(VPNContext.shouldAsk(noTunnel))
        let r = noTunnel.applyingVPNAnswer(.mine)
        XCTAssertEqual(r.findings.first { $0.id == "network.dns.transit" }?.severity, .warning)
        XCTAssertFalse(r.findings.contains { $0.title.hasPrefix("Expected with your VPN") })
        // With the tunnel present, the same answer still explains it.
        XCTAssertEqual(vpnScan.applyingVPNAnswer(.mine).findings.first { $0.id == "network.dns.transit" }?.severity, .info)
    }

    /// Old history files have no vpnAnswer key and must still decode.
    func testDecodesHistoryWithoutVPNAnswer() throws {
        let data = try JSONEncoder().encode(vpnScan)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "vpnAnswer")
        let decoded = try JSONDecoder().decode(ScanReport.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.vpnAnswer)
    }
}

/// Regression: ExpressVPN wasn't detected as a VPN (the app asked "Are you using a VPN?"
/// instead of "Is this VPN yours?"), so the user's answer couldn't be remembered.
final class VPNInterfaceDetectorTests: XCTestCase {
    func testExpressVPNStyleTunnelIsDetected() {
        let interfaces = [
            InterfaceRecord(name: "en0", isUp: true, addresses: ["192.168.1.20", "fe80::1%en0"]),
            InterfaceRecord(name: "utun0", isUp: true, addresses: ["fe80::a1b2%utun0"]),   // iOS system tunnel
            InterfaceRecord(name: "utun1", isUp: true, addresses: ["fe80::c3d4%utun1"]),   // iOS system tunnel
            InterfaceRecord(name: "utun4", isUp: true, addresses: ["10.123.0.5"]),          // the VPN
        ]
        XCTAssertEqual(VPNInterfaceDetector.activeTunnels(interfaces), ["utun4"])
    }

    func testSystemTunnelsAloneAreNotAVPN() {
        let interfaces = (0..<4).map { InterfaceRecord(name: "utun\($0)", isUp: true, addresses: ["fe80::\($0 + 1)%utun\($0)"]) }
        XCTAssertTrue(VPNInterfaceDetector.activeTunnels(interfaces).isEmpty)
    }

    func testDownTunnelIsIgnoredAndIPv6VPNCounts() {
        XCTAssertTrue(VPNInterfaceDetector.activeTunnels([InterfaceRecord(name: "utun3", isUp: false, addresses: ["10.0.0.2"])]).isEmpty)
        XCTAssertEqual(VPNInterfaceDetector.activeTunnels([InterfaceRecord(name: "utun5", isUp: true, addresses: ["fd00:1234::2"])]), ["utun5"])
        // Wi-Fi Calling's ipsec tunnel must not count as a VPN.
        XCTAssertTrue(VPNInterfaceDetector.activeTunnels([InterfaceRecord(name: "ipsec0", isUp: true, addresses: ["2607:fb90::7"])]).isEmpty)
    }

    /// Records copied from a real iPhone (iOS 26) probe: iOS keeps dozens of utun interfaces,
    /// two of them with 192.0.0.6 and an fd74:6572:6d6e:7573:: ULA. None of those is a VPN.
    /// utun18 is ExpressVPN's tunnel from the same phone. It shares the link-local address with
    /// the system tunnels, so only its 100.64/10 and fd00:cafe:face:: addresses identify it.
    func testRealIPhoneSystemTunnelsAreNotAVPN() {
        let interfaces = [
            InterfaceRecord(name: "utun0", isUp: true, addresses: ["192.0.0.6", "fd74:6572:6d6e:7573:d:987e:d78b:e0c9", "fe80::2ad5:b1ff:fe5a:7dcc%utun0"]),
            InterfaceRecord(name: "utun4", isUp: true, addresses: ["192.0.0.6", "fd74:6572:6d6e:7573:d:987e:d78b:e0c9", "fe80::2ad5:b1ff:fe5a:7dcc%utun4"]),
            InterfaceRecord(name: "utun1", isUp: true, addresses: ["fe80::4b6b:654f:e877:a8f7%utun1"]),
            InterfaceRecord(name: "utun12", isUp: true, addresses: []),
            InterfaceRecord(name: "pdp_ip0", isUp: true, addresses: ["192.0.0.2", "2605:8d80:58c0:5145::1"]),
        ]
        XCTAssertTrue(VPNInterfaceDetector.activeTunnels(interfaces).isEmpty)
        // ...while a real VPN tunnel next to them is still found.
        let withVPN = interfaces + [InterfaceRecord(name: "utun18", isUp: true, addresses: ["100.64.100.2", "fe80::2ad5:b1ff:fe5a:7dcc%utun18", "fd00:cafe:face::2"])]
        XCTAssertEqual(VPNInterfaceDetector.activeTunnels(withVPN), ["utun18"])
        // Either of its addresses alone is enough; the shared link-local never is.
        XCTAssertEqual(VPNInterfaceDetector.activeTunnels([InterfaceRecord(name: "utun18", isUp: true, addresses: ["fd00:cafe:face::2"])]), ["utun18"])
        XCTAssertTrue(VPNInterfaceDetector.activeTunnels([InterfaceRecord(name: "utun18", isUp: true, addresses: ["fe80::2ad5:b1ff:fe5a:7dcc%utun18"])]).isEmpty)
    }

    func testRoutableAddresses() {
        XCTAssertTrue(VPNInterfaceDetector.isRoutable("10.8.0.1"))
        XCTAssertFalse(VPNInterfaceDetector.isRoutable("169.254.10.1"))
        XCTAssertFalse(VPNInterfaceDetector.isRoutable("fe80::1%utun0"))
        XCTAssertFalse(VPNInterfaceDetector.isRoutable("::"))
        XCTAssertTrue(VPNInterfaceDetector.isRoutable("2001:db8::5"))
        XCTAssertFalse(VPNInterfaceDetector.isRoutable("192.0.0.6"))
        XCTAssertFalse(VPNInterfaceDetector.isRoutable("fd74:6572:6d6e:7573:d:987e:d78b:e0c9"))
        XCTAssertTrue(VPNInterfaceDetector.isRoutable("fd00:1234::2"), "other ULAs (WireGuard) still count")
    }
}

final class DNSDeepDiveTests: XCTestCase {
    private func clean() -> DNSDeepDiveObservation {
        var o = DNSDeepDiveObservation()
        o.configuredServers = ["192.168.0.1"]
        o.resolverEgressIP = "172.253.4.5"
        o.cloudflare = ResolverReply(answered: true, rcode: 0, texts: ["YYZ"], milliseconds: 12)
        o.google = ResolverReply(answered: true, rcode: 0, texts: ["172.253.4.5", "edns0-client-subnet 99.1.2.0/24"], milliseconds: 15)
        o.dohWorks = true
        o.dotReachable = true
        o.canariesCorrect = true
        o.inventsAnswers = false
        o.validatesDNSSEC = true
        o.sites = [SiteCheck(host: "www.chase.com", verified: true), SiteCheck(host: "www.paypal.com", verified: true)]
        o.lookupMilliseconds = 30
        return o
    }

    func testHonestUninterceptedDNS() {
        let r = DNSDeepDiveEvaluator.evaluate(clean())
        XCTAssertEqual(r.verdict, .honest)
        XCTAssertTrue(r.actions.isEmpty)
        XCTAssertTrue(r.sections[1].rows[0].value.contains("data center YYZ"))
    }

    /// The user's case: a home router answers everything itself, honestly.
    func testRouterInterceptionIsHonestButHandledLocally() {
        var o = clean()
        o.cloudflare = ResolverReply(answered: true, rcode: 0, texts: ["dnsmasq-2.89"], milliseconds: 4)
        o.google = ResolverReply(answered: true, rcode: 0, texts: ["99.230.1.1"], milliseconds: 9)
        o.softwareBanner = "dnsmasq-2.89"
        let r = DNSDeepDiveEvaluator.evaluate(o)
        XCTAssertEqual(r.verdict, .handledLocally)
        XCTAssertTrue(r.headline.hasPrefix("Your Wi-Fi router handles your DNS"))
        XCTAssertTrue(r.sections[0].rows.contains { $0.value.contains("home routers") })
    }

    func testVPNIsNamedAsTheHandler() {
        var o = clean()
        o.vpnActive = true
        o.configuredServers = ["10.0.0.1"]
        o.cloudflare = ResolverReply(answered: true, rcode: 5, texts: [], milliseconds: 30)
        let r = DNSDeepDiveEvaluator.evaluate(o)
        XCTAssertEqual(r.verdict, .handledLocally)
        XCTAssertTrue(r.headline.hasPrefix("Your VPN"))
        XCTAssertTrue(r.sections[0].rows[0].value.contains("your VPN's DNS server"))
        // iOS often hides the VPN's DNS server address: say so instead of "couldn't read".
        o.configuredServers = []
        let hidden = DNSDeepDiveEvaluator.evaluate(o)
        XCTAssertTrue(hidden.sections[0].rows[0].value.contains("iOS doesn't show its address"))
        XCTAssertEqual(hidden.sections[0].rows[0].status, .neutral)
        XCTAssertTrue(hidden.sections[1].rows[0].value.contains("refused the request"))
    }

    func testFakeCertificateMeansTampering() {
        var o = clean()
        o.sites.append(SiteCheck(host: "www.coinbase.com", verified: false))
        let r = DNSDeepDiveEvaluator.evaluate(o)
        XCTAssertEqual(r.verdict, .tampering)
        XCTAssertTrue(r.actions.first?.contains("passwords") == true)
    }

    func testWrongCanaryMeansTampering() {
        var o = clean()
        o.canariesCorrect = false
        XCTAssertEqual(DNSDeepDiveEvaluator.evaluate(o).verdict, .tampering)
    }

    func testInventedAnswersAreMeddling() {
        var o = clean()
        o.inventsAnswers = true
        XCTAssertEqual(DNSDeepDiveEvaluator.evaluate(o).verdict, .meddling)
    }

    func testOffline() {
        XCTAssertEqual(DNSDeepDiveEvaluator.evaluate(DNSDeepDiveObservation()).verdict, .offline)
    }

    func testAdviceForBlockedEncryptedDNSAndNoDNSSEC() {
        var o = clean()
        o.dohWorks = false
        o.validatesDNSSEC = false
        let r = DNSDeepDiveEvaluator.evaluate(o)
        XCTAssertTrue(r.actions.contains { $0.contains("blocks encrypted DNS") })
        XCTAssertTrue(r.actions.contains { $0.contains("DNSSEC") })
    }

    func testServerAndSoftwareDescriptions() {
        XCTAssertEqual(DNSDeepDiveEvaluator.providerName(for: "9.9.9.9"), "Quad9")
        XCTAssertTrue(DNSDeepDiveEvaluator.describeServer("192.168.1.1", vpnActive: false).contains("router"))
        XCTAssertTrue(DNSDeepDiveEvaluator.describeServer("24.153.22.67", vpnActive: false).contains("internet provider"))
        XCTAssertTrue(DNSDeepDiveEvaluator.describeSoftware("9.18.24-1-Debian").contains("BIND"))
        XCTAssertTrue(DNSDeepDiveEvaluator.describeSoftware("unbound 1.19.0").contains("Unbound"))
        XCTAssertTrue(DNSDeepDiveEvaluator.isGenuineGoogle(ResolverReply(answered: true, rcode: 0, texts: ["2404:6800:4003::1"], milliseconds: 1)))
        XCTAssertFalse(DNSDeepDiveEvaluator.isGenuineGoogle(ResolverReply(answered: true, rcode: 0, texts: ["99.230.1.1"], milliseconds: 1)))
    }

    func testRawMeasurementHelpers() {
        XCTAssertEqual(DNSDeepDiveEvaluator.canariesCorrect(["one.one.one.one": ["1.1.1.1"], "dns.google": ["8.8.8.8"]]), true)
        XCTAssertEqual(DNSDeepDiveEvaluator.canariesCorrect(["one.one.one.one": ["10.0.0.5"]]), false)
        XCTAssertNil(DNSDeepDiveEvaluator.canariesCorrect(["one.one.one.one": []]))
        XCTAssertEqual(DNSDeepDiveEvaluator.dnssecValidation(brokenAnswers: [], controlAnswers: ["1.2.3.4"]), true)
        XCTAssertEqual(DNSDeepDiveEvaluator.dnssecValidation(brokenAnswers: ["5.6.7.8"], controlAnswers: ["1.2.3.4"]), false)
        XCTAssertNil(DNSDeepDiveEvaluator.dnssecValidation(brokenAnswers: [], controlAnswers: []))
        let rdap: [String: Any] = ["name": "ROGERS-CABLE", "entities": [
            ["roles": ["abuse"], "vcardArray": ["vcard", [["fn", [:], "text", "Abuse Desk"]]]],
            ["roles": ["registrant"], "vcardArray": ["vcard", [["version", [:], "text", "4.0"], ["fn", [:], "text", "Rogers Communications Canada Inc."]]]],
        ]]
        XCTAssertEqual(DNSDeepDiveEvaluator.rdapOwner(rdap), "Rogers Communications Canada Inc.")
        XCTAssertEqual(DNSDeepDiveEvaluator.rdapOwner(["name": "COMCAST-7922"]), "COMCAST-7922")
        XCTAssertEqual(DNSDeepDiveEvaluator.reply(.answered(rcode: 0, texts: ["YYZ"]), milliseconds: 9).texts, ["YYZ"])
        XCTAssertFalse(DNSDeepDiveEvaluator.reply(.noResponse, milliseconds: 9).answered)
    }

    func testAISummaryIncludesEverySection() {
        let s = DNSDeepDiveEvaluator.evaluate(clean()).aiSummary
        XCTAssertTrue(s.contains("Who answers your lookups") && s.contains("Are the answers honest?"))
    }
}

final class DNSWatchTests: XCTestCase {
    private func observation(owner: String = "Rogers Communications Canada Inc.", cloudflare: [String] = ["YYZ"],
                             invents: Bool = false, dnssec: Bool = true) -> DNSDeepDiveObservation {
        var o = DNSDeepDiveObservation()
        o.configuredServers = ["192.168.0.1"]
        o.resolverEgressIP = "64.71.255.198"
        o.resolverEgressOwner = owner
        o.cloudflare = ResolverReply(answered: !cloudflare.isEmpty, rcode: 0, texts: cloudflare, milliseconds: 10)
        o.inventsAnswers = invents
        o.validatesDNSSEC = dnssec
        o.dohWorks = true
        return o
    }
    private let key = DNSWatch.networkKey(interface: "wifi", servers: ["192.168.0.1"], vpn: false)
    private func profile(_ o: DNSDeepDiveObservation, daysAgo: Double = 0) -> DNSProfile {
        DNSProfile(networkKey: key, observation: o, date: Date().addingTimeInterval(-daysAgo * 86_400))
    }

    func testFirstVisitLearns() {
        let out = DNSWatch.check(previous: nil, current: profile(observation()))
        XCTAssertEqual(out.findings.first?.severity, .info)
        XCTAssertNil(out.pending)
    }

    func testUnchangedPasses() {
        let first = profile(observation(), daysAgo: 10)
        let out = DNSWatch.check(previous: first, current: profile(observation(owner: "ROGERS-CABLE")))
        XCTAssertEqual(out.findings.first?.severity, .pass)
        XCTAssertEqual(out.stored.firstSeen, first.firstSeen)
    }

    /// A router whose upstream was switched to an attacker's resolver.
    func testOwnerChangeWarnsAndIsNotLearned() {
        let first = profile(observation(), daysAgo: 10)
        let out = DNSWatch.check(previous: first, current: profile(observation(owner: "Shady Hosting LLC")))
        XCTAssertEqual(out.findings.first?.id, "network.watch.dns.changed")
        XCTAssertEqual(out.findings.first?.severity, .warning)
        XCTAssertEqual(out.stored.egressOwner, first.egressOwner, "the bad state must not become the baseline")
        XCTAssertEqual(out.pending?.egressOwner, "Shady Hosting LLC")
        // Next scan, same bad state: still warns.
        let again = DNSWatch.check(previous: out.stored, current: profile(observation(owner: "Shady Hosting LLC")))
        XCTAssertEqual(again.findings.first?.severity, .warning)
    }

    func testNewInterceptionAndWeakeningWarn() {
        let first = profile(observation(), daysAgo: 3)
        let intercepted = DNSWatch.compare(previous: first, current: profile(observation(cloudflare: ["dnsmasq-2.90"])))
        XCTAssertEqual(intercepted.first?.severity, .warning)
        XCTAssertEqual(DNSWatch.compare(previous: first, current: profile(observation(invents: true))).first?.severity, .warning)
        XCTAssertEqual(DNSWatch.compare(previous: first, current: profile(observation(dnssec: false))).first?.severity, .warning)
    }

    func testPacketLossIsNotAChange() {
        let first = profile(observation(), daysAgo: 3)
        let out = DNSWatch.check(previous: first, current: profile(observation(cloudflare: [])))
        XCTAssertEqual(out.findings.first?.severity, .pass)
        XCTAssertEqual(out.stored.cloudflare, .direct)
    }

    func testImprovementIsInfo() {
        let first = profile(observation(cloudflare: ["dnsmasq"], dnssec: false), daysAgo: 3)
        let f = DNSWatch.compare(previous: first, current: profile(observation()))
        XCTAssertEqual(f.first?.severity, .info)
        XCTAssertEqual(f.first?.title, "This network's DNS improved")
    }

    func testNetworkKeySeparatesVPNAndPrunes() {
        XCTAssertNotEqual(DNSWatch.networkKey(interface: "wifi", servers: ["a"], vpn: true),
                          DNSWatch.networkKey(interface: "wifi", servers: ["a"], vpn: false))
        var many: [String: DNSProfile] = [:]
        for i in 0..<40 {
            var p = profile(observation(), daysAgo: Double(i))
            p.networkKey = "n\(i)"
            many[p.networkKey] = p
        }
        let kept = DNSWatch.prune(many)
        XCTAssertEqual(kept.count, 30)
        XCTAssertNotNil(kept["n0"])
        XCTAssertNil(kept["n39"])
    }

    /// iOS hides a VPN's DNS address, so all VPN locations share a key. Switching location
    /// moves lookups to a new owner: that's the user's choice, not an attack on the network.
    func testVPNLocationChangeIsLearnedNotWarned() {
        let vpnKey = DNSWatch.networkKey(interface: "wifi", servers: [], vpn: true)
        var first = DNSProfile(networkKey: vpnKey, observation: observation(owner: "VPN Consumer Vancouver", cloudflare: ["unbound"]),
                               date: Date().addingTimeInterval(-86_400))
        first.networkKey = vpnKey
        let now = DNSProfile(networkKey: vpnKey, observation: observation(owner: "M247 Europe SRL", cloudflare: ["unbound"]))
        let out = DNSWatch.check(previous: first, current: now)
        XCTAssertEqual(out.findings.first?.severity, .info)
        XCTAssertEqual(out.findings.first?.title, "Your VPN's DNS changed")
        XCTAssertNil(out.pending)
        XCTAssertEqual(out.stored.egressOwner, "M247 Europe SRL")
    }

    func testSoftwareUpdateIsNotAChange() {
        XCTAssertEqual(DNSWatch.softwareFamily("unbound 1.17.1"), DNSWatch.softwareFamily("Unbound 1.19.0"))
        XCTAssertEqual(DNSWatch.softwareFamily("dnsmasq-2.89"), DNSWatch.softwareFamily("dnsmasq-2.90"))
        XCTAssertNotEqual(DNSWatch.softwareFamily("dnsmasq-2.90"), DNSWatch.softwareFamily("unbound 1.19.0"))
        var a = profile(observation(), daysAgo: 3); a.interceptorSoftware = "unbound 1.17.1"
        var b = profile(observation()); b.interceptorSoftware = "unbound 1.19.0"
        XCTAssertEqual(DNSWatch.compare(previous: a, current: b).first?.severity, .pass)
        b.interceptorSoftware = "dnsmasq-2.90"
        XCTAssertEqual(DNSWatch.compare(previous: a, current: b).first?.severity, .warning)
    }

    func testForwardingNoteExplainsIPhoneFeatures() {
        var o = observation(owner: "Cloudflare, Inc.")
        XCTAssertTrue(DNSDeepDiveEvaluator.forwardingNote(o)?.contains("iCloud Private Relay") == true)
        o.resolverEgressOwner = "Rogers Communications Canada Inc."
        XCTAssertNil(DNSDeepDiveEvaluator.forwardingNote(o))
        o.resolverEgressOwner = "Google LLC"
        o.vpnActive = true
        XCTAssertNil(DNSDeepDiveEvaluator.forwardingNote(o))
    }
}

final class TierTestsTests: XCTestCase {
    func testEachTierAddsTestsAndIncludesLowerOnes() {
        XCTAssertFalse(TierTests.added(by: .free).isEmpty)
        XCTAssertFalse(TierTests.added(by: .ultra).isEmpty)
        XCTAssertFalse(TierTests.added(by: .max).isEmpty)
        XCTAssertLessThan(TierTests.included(in: .free).count, TierTests.included(in: .ultra).count)
        XCTAssertLessThan(TierTests.included(in: .ultra).count, TierTests.included(in: .max).count)
        XCTAssertEqual(TierTests.included(in: .max).count, TierTests.all.count)
        XCTAssertEqual(Set(TierTests.all.map(\.name)).count, TierTests.all.count, "names must be unique")
        XCTAssertTrue(TierTests.all.allSatisfy { !$0.what.isEmpty && !$0.why.isEmpty && !$0.when.isEmpty })
    }

    func testNamedTestsExistAtTheirTier() {
        XCTAssertEqual(TierTests.named(TierTests.bankingSweep).tier, .ultra)
        XCTAssertEqual(TierTests.named(TierTests.dnsDeepDive).tier, .ultra)
        XCTAssertEqual(TierTests.named(TierTests.passwordCheck).tier, .ultra)
        XCTAssertEqual(TierTests.named(TierTests.watchedSites).tier, .max)
        XCTAssertEqual(TierTests.named(TierTests.fullAudit).tier, .max)
    }

    func testBankingSweepSizes() {
        XCTAssertEqual(TierTests.bankingSitesChecked(for: .free), 6)
        XCTAssertEqual(TierTests.bankingSitesChecked(for: .ultra), CertificateHeuristics.highValueHosts.count)
        XCTAssertEqual(TierTests.bankingSitesChecked(for: .max), CertificateHeuristics.highValueHosts.count)
    }
}

final class WatchedSitesTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(WatchedSites.normalize(" https://Online.MyBank.com/login?x=1 "), "online.mybank.com")
        XCTAssertEqual(WatchedSites.normalize("mybank.com."), "mybank.com")
        XCTAssertEqual(WatchedSites.normalize("user@mail.example.org:443"), "mail.example.org")
        XCTAssertNil(WatchedSites.normalize("not a site"))
        XCTAssertNil(WatchedSites.normalize("localhost"))
        XCTAssertNil(WatchedSites.normalize("192.168.0.1"))
        XCTAssertNil(WatchedSites.normalize("-bad.com"))
    }

    func testAddingDeduplicatesAndCaps() {
        var list: [String] = []
        list = WatchedSites.adding("mybank.com", to: list).list
        XCTAssertNotNil(WatchedSites.adding("https://mybank.com/", to: list).error)
        for i in 1..<TierTests.maxWatchedSites { list = WatchedSites.adding("site\(i).com", to: list).list }
        XCTAssertEqual(list.count, TierTests.maxWatchedSites)
        XCTAssertNotNil(WatchedSites.adding("onemore.com", to: list).error)
    }

    private func obs(_ host: String, trusted: Bool = true, certFail: Bool = false, error: String? = nil,
                     system: [String] = ["93.184.216.34"], doh: [String]? = ["93.184.216.34"]) -> WatchedSites.Observation {
        WatchedSites.Observation(host: host,
                                 tls: TLSObservation(host: host, chainSubjects: [], trusted: trusted, error: error, certificateFailure: certFail),
                                 systemAnswers: system, dohAnswers: doh)
    }

    func testAllGenuinePasses() {
        let f = WatchedSites.evaluate([obs("mybank.com"), obs("work.example.com")])
        XCTAssertEqual(f.count, 1)
        XCTAssertEqual(f.first?.severity, .pass)
    }

    func testFakeCertificateAndRedirectAreCritical() {
        let f = WatchedSites.evaluate([obs("mybank.com", trusted: false, certFail: true, error: "untrusted"),
                                       obs("mail.example.com", system: ["192.168.1.50"])])
        XCTAssertEqual(f.filter { $0.severity == .critical }.count, 2)
        XCTAssertFalse(f.contains { $0.severity == .pass })
    }

    func testUnreachableIsInfoNotAlarm() {
        let f = WatchedSites.evaluate([obs("slow.example.com", trusted: false, error: "timed out"), obs("mybank.com")])
        XCTAssertEqual(f.first { $0.id == "network.watched.unreachable" }?.severity, .info)
        XCTAssertTrue(f.contains { $0.severity == .pass })
    }

    func testEmptyListReportsNothing() {
        XCTAssertTrue(WatchedSites.evaluate([]).isEmpty)
    }
}

final class PwnedPasswordsTests: XCTestCase {
    // SHA-1("password") = 5BAA61E4C9B93F3F0682250B6CF8331B7EE68FD8
    func testSplitSendsOnlyFiveCharacters() {
        let s = PwnedPasswords.split(sha1Hex: "5baa61e4c9b93f3f0682250b6cf8331b7ee68fd8")
        XCTAssertEqual(s?.prefix, "5BAA6")
        XCTAssertEqual(s?.suffix, "1E4C9B93F3F0682250B6CF8331B7EE68FD8")
        XCTAssertNil(PwnedPasswords.split(sha1Hex: "xyz"))
    }

    func testCountParsesRangeResponseAndIgnoresPadding() {
        let body = "003D68EB55068C33ACE09247EE4C639306B:3\r\n1E4C9B93F3F0682250B6CF8331B7EE68FD8:10434004\r\n0123456789ABCDEF0123456789ABCDEF012:0\r\n"
        XCTAssertEqual(PwnedPasswords.count(suffix: "1e4c9b93f3f0682250b6cf8331b7ee68fd8", in: body), 10_434_004)
        XCTAssertEqual(PwnedPasswords.count(suffix: "0123456789ABCDEF0123456789ABCDEF012", in: body), 0)
        XCTAssertEqual(PwnedPasswords.count(suffix: "FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF", in: body), 0)
    }

    func testVerdicts() {
        XCTAssertTrue(PwnedPasswords.verdict(count: 0).safe)
        XCTAssertFalse(PwnedPasswords.verdict(count: 3).safe)
        XCTAssertTrue(PwnedPasswords.verdict(count: 1).title.contains("once"))
    }
}

final class TermsTests: XCTestCase {
    func testAcceptanceIsRequiredUntilTheCurrentVersion() {
        XCTAssertTrue(Terms.needsAcceptance(acceptedVersion: 0), "never accepted")
        XCTAssertTrue(Terms.needsAcceptance(acceptedVersion: Terms.currentVersion - 1), "older terms")
        XCTAssertFalse(Terms.needsAcceptance(acceptedVersion: Terms.currentVersion))
    }

    func testLimitationsCoverTheEssentials() {
        let text = Terms.limitations.map { $0.title + " " + $0.detail }.joined(separator: " ").lowercased()
        for essential in ["guarantee", "ios", "spyware", "vpn", "ai can be wrong", "bill", "bank"] {
            XCTAssertTrue(text.contains(essential), "limitations should mention \(essential)")
        }
        XCTAssertEqual(Set(Terms.limitations.map(\.title)).count, Terms.limitations.count)
    }
}

final class KeyTestTests: XCTestCase {
    private func err(_ message: String, type: String? = nil) -> [String: Any] {
        var e: [String: Any] = ["message": message]
        if let type { e["type"] = type }
        return ["error": e]
    }

    func testSuccess() {
        XCTAssertEqual(KeyTest.classify(status: 200, body: [:]), .works)
        XCTAssertTrue(KeyTest.message(.works, provider: "Anthropic", model: "claude-opus-5-5", milliseconds: 820).contains("0.8 s"))
    }

    /// Real error shapes from each provider.
    func testProviderErrors() {
        // Anthropic
        XCTAssertEqual(KeyTest.classify(status: 401, body: err("invalid x-api-key", type: "authentication_error")), .keyRejected)
        XCTAssertEqual(KeyTest.classify(status: 400, body: err("Your credit balance is too low to access the Anthropic API.", type: "invalid_request_error")), .noCredit)
        XCTAssertEqual(KeyTest.classify(status: 404, body: err("model: claude-nope", type: "not_found_error")), .modelNotFound)
        XCTAssertEqual(KeyTest.classify(status: 529, body: err("Overloaded", type: "overloaded_error")), .providerDown(529))
        XCTAssertEqual(KeyTest.classify(status: 429, body: err("Number of request tokens has exceeded your per-minute rate limit", type: "rate_limit_error")), .rateLimited)
        // Gemini: a bad key is a 400
        XCTAssertEqual(KeyTest.classify(status: 400, body: ["error": ["message": "API key not valid. Please pass a valid API key.", "status": "INVALID_ARGUMENT"]]), .keyRejected)
        XCTAssertEqual(KeyTest.classify(status: 429, body: ["error": ["message": "Resource has been exhausted (e.g. check quota).", "status": "RESOURCE_EXHAUSTED"]]), .rateLimited)
        // OpenAI-compatible (xAI, Apex)
        XCTAssertEqual(KeyTest.classify(status: 400, body: ["error": "Incorrect API key provided: xai-****", "code": "Client specified an invalid argument"]), .keyRejected)
        XCTAssertEqual(KeyTest.classify(status: 403, body: ["error": "Your newly created team doesn't have any credits yet."]), .noCredit)
        XCTAssertEqual(KeyTest.classify(status: 429, body: ["error": ["message": "You exceeded your current quota", "code": "insufficient_quota"]]), .noCredit)
        XCTAssertEqual(KeyTest.classify(status: 400, body: ["error": ["message": "The model `grok-9` does not exist"]]), .modelNotFound)
    }

    func testMessagesNameTheFix() {
        XCTAssertTrue(KeyTest.message(.noCredit, provider: "Anthropic", model: "m", milliseconds: 0).contains("credit"))
        XCTAssertTrue(KeyTest.message(.modelNotFound, provider: "Google", model: "gemini-x", milliseconds: 0).contains("gemini-x"))
        XCTAssertFalse(KeyTest.prompt.isEmpty)
    }
}

/// A remembered "it's my VPN" answer must not excuse DNS warnings forever: the question comes
/// back every `VPNAnswerFreshness.maxAge`, and the user can reset it from Settings at any time.
final class VPNAnswerFreshnessTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNeverAnswered() {
        XCTAssertEqual(VPNAnswerFreshness.state(answer: nil, answeredAt: nil, now: now), .neverAnswered)
        XCTAssertNil(VPNAnswerFreshness.usableAnswer(answer: nil, answeredAt: now, now: now))
        XCTAssertFalse(VPNAnswerFreshness.needsReconfirm(answer: nil, answeredAt: now, now: now))
    }

    func testFreshAnswerIsUsable() {
        let answered = now.addingTimeInterval(-6 * 86_400)
        XCTAssertEqual(VPNAnswerFreshness.usableAnswer(answer: .mine, answeredAt: answered, now: now), .mine)
        XCTAssertFalse(VPNAnswerFreshness.needsReconfirm(answer: .mine, answeredAt: answered, now: now))
    }

    func testAnswerExpiresAfterMaxAge() {
        let justUnder = now.addingTimeInterval(-(VPNAnswerFreshness.maxAge - 60))
        XCTAssertEqual(VPNAnswerFreshness.usableAnswer(answer: .mine, answeredAt: justUnder, now: now), .mine)

        let exactly = now.addingTimeInterval(-VPNAnswerFreshness.maxAge)
        XCTAssertNil(VPNAnswerFreshness.usableAnswer(answer: .mine, answeredAt: exactly, now: now))
        XCTAssertTrue(VPNAnswerFreshness.needsReconfirm(answer: .mine, answeredAt: exactly, now: now))
    }

    /// Answers stored before timestamps existed (or typed straight into Settings) get confirmed
    /// once rather than trusted indefinitely.
    func testAnswerWithoutTimestampNeedsConfirming() {
        XCTAssertNil(VPNAnswerFreshness.usableAnswer(answer: .mine, answeredAt: nil, now: now))
        XCTAssertTrue(VPNAnswerFreshness.needsReconfirm(answer: .mine, answeredAt: nil, now: now))
    }

    /// A clock that moves backwards must not make an old answer valid forever.
    func testFutureTimestampIsTreatedAsStale() {
        let future = now.addingTimeInterval(86_400)
        XCTAssertNil(VPNAnswerFreshness.usableAnswer(answer: .mine, answeredAt: future, now: now))
        XCTAssertTrue(VPNAnswerFreshness.needsReconfirm(answer: .mine, answeredAt: future, now: now))
    }

    func testStaleAnswerStopsExcusingFindings() {
        let findings = [
            Finding(id: "network.dns.transit", category: .network, title: "DNS requests are being intercepted", detail: "D.", severity: .warning),
            Finding(id: "network.vpn", category: .network, title: "VPN tunnel", detail: "D.", severity: .info),
        ]
        let scan = ScanReport(kind: .full, findings: findings)

        // Fresh answer: applied to the scan, so the warning becomes informational and the
        // question stops being asked.
        let fresh = ScanReport(kind: .full, findings: VPNContext.apply(.mine, to: findings))
        XCTAssertEqual(fresh.findings.first { $0.id == "network.dns.transit" }?.severity, .info)
        XCTAssertFalse(VPNContext.shouldAsk(fresh))

        // Stale answer: scans must not use it, so the warning is reported and the card returns.
        let staleAnswer = VPNAnswerFreshness.usableAnswer(answer: .mine,
                                                          answeredAt: now.addingTimeInterval(-8 * 86_400),
                                                          now: now)
        XCTAssertNil(staleAnswer)
        XCTAssertEqual(scan.findings.first { $0.id == "network.dns.transit" }?.severity, .warning)
        XCTAssertTrue(VPNContext.shouldAsk(scan))
    }

    func testSevenDaysIsTheAdvertisedWindow() {
        XCTAssertEqual(VPNAnswerFreshness.days, 7)
    }
}
