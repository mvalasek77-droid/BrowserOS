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
