import XCTest
@testable import AIShield

final class InvestigatorTests: XCTestCase {
    func testParsesVerdictConfidenceAndBody() {
        let text = """
        **VERDICT: Likely scam**
        CONFIDENCE: High
        - paypa1-secure.top was registered 3 days ago (inspect_link)
        Do this: Delete the message.
        """
        let r = Investigator.parse(text, provider: .apple)
        XCTAssertEqual(r.verdict, .likelyScam)
        XCTAssertEqual(r.confidence, "High")
        XCTAssertTrue(r.body.hasPrefix("- paypa1-secure.top"))
        XCTAssertFalse(r.body.contains("VERDICT"))
    }

    func testMissingVerdictKeepsWholeBody() {
        let r = Investigator.parse("Could not decide.", provider: .anthropic)
        XCTAssertNil(r.verdict)
        XCTAssertEqual(r.body, "Could not decide.")
    }

    func testMessageIsFencedAsUntrustedAndTruncatedOnDevice() {
        let long = String(repeating: "a", count: 10_000)
        let analysis = MessageThreatAnalyzer.analyze(long)
        let prompt = Investigator.prompt(for: .message(long, analysis), compact: true)
        XCTAssertTrue(prompt.contains("<case>") && prompt.contains("</case>"))
        XCTAssertLessThan(prompt.count, 4_000)
        XCTAssertTrue(Investigator.systemPrompt(depth: .focused, webSearch: false).contains("untrusted"))
    }

    /// Every plan, the on-device one included, must weigh innocent explanations before an attack verdict.
    func testEvidenceRulesAtEveryDepth() {
        for depth in [HuntDepth.focused, .deep, .exhaustive] {
            let p = Investigator.systemPrompt(depth: depth, webSearch: false)
            XCTAssertTrue(p.contains("Evidence rules"))
            XCTAssertTrue(p.contains("Certificate Transparency"))
            XCTAssertTrue(p.contains("own VPN"))
        }
    }

    /// The on-device case keeps warnings first, in full, with their context.
    func testCompactScanCaseKeepsWarningsAndContext() {
        var findings = (0..<8).map { Finding(id: "info.\($0)", category: .network, title: "Note \($0)", detail: "fine", severity: .info) }
        let detail = "The chain for github.com is github.com → YE2 → Root YE → ISRG Root X2. " + String(repeating: "x", count: 200) + " END"
        findings.append(Finding(id: "network.tls.unexpected.github.com", category: .network, title: "Unexpected certificate authority for github.com",
                                detail: detail, severity: .warning, aiContext: "CT unconfirmed."))
        let report = ScanReport(kind: .full, findings: findings)
        let prompt = Investigator.prompt(for: .scan(report), compact: true)
        XCTAssertTrue(prompt.contains("END"), "warning detail was cut")
        XCTAssertTrue(prompt.contains("Context: CT unconfirmed."))
        let lines = prompt.split(separator: "\n").filter { $0.hasPrefix("- [") }
        XCTAssertTrue(lines.first?.contains("Unexpected certificate authority") == true)
        XCTAssertEqual(lines.count, 6)
    }

    func testWebSearchInstructionOnlyWhenSupported() {
        XCTAssertTrue(Investigator.systemPrompt(depth: .deep, webSearch: true).contains("Search the web"))
        XCTAssertFalse(Investigator.systemPrompt(depth: .focused, webSearch: false).contains("Search the web"))
    }

    func testProviderDisclosuresNameTheCompany() {
        for p in AIProviderKind.allCases where !p.isOnDevice {
            XCTAssertTrue(p.dataDisclosure.contains(p.companyName), p.rawValue)
            XCTAssertTrue(p.requiresKey)
        }
        XCTAssertTrue(AIProviderKind.apple.dataDisclosure.contains("entirely on this iPhone"))
    }

    func testToolSpecsAreValidJSONSchemas() throws {
        for spec in InvestigatorToolbox.specs {
            XCTAssertEqual(spec.parameters["type"] as? String, "object")
            XCTAssertNotNil(spec.parameters["required"] as? [String])
            XCTAssertNoThrow(try JSONSerialization.data(withJSONObject: spec.parameters))
        }
    }
}

final class GuideTests: XCTestCase {
    func testChaptersAreUniqueAndNonEmpty() {
        let ids = Guide.chapters.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
        XCTAssertTrue(Guide.chapters.allSatisfy { !$0.blocks.isEmpty && $0.minutes > 0 })
    }

    /// The guide's "Try it" sample must actually demonstrate a scam verdict.
    func testSampleScamIsFlagged() {
        let a = MessageThreatAnalyzer.analyze(Guide.sampleScam)
        XCTAssertEqual(a.verdict, .likelyScam)
        XCTAssertTrue(a.links.contains { $0.isSuspicious })
    }

    /// OpenAI is a full provider: Ultra, its own endpoint and key page, setup steps, fees.
    func testOpenAIProviderIsComplete() {
        let p = AIProviderKind.openai
        XCTAssertEqual(p.requiredTier, .ultra)
        XCTAssertEqual(p.companyName, "OpenAI")
        XCTAssertEqual(p.defaultBaseURL, "https://api.openai.com/v1")
        XCTAssertFalse(p.requiresBaseURL, "the endpoint is built in, unlike Apex AI")
        XCTAssertFalse(p.defaultModel.isEmpty)
        XCTAssertNotNil(p.keyHelpURL)
        XCTAssertNotNil(p.pricingURL)
        XCTAssertFalse(p.keySteps.isEmpty)
        XCTAssertTrue(p.feeSummary.contains("OpenAI"))
    }

    func testGuideExplainsPricing() {
        let plans = Guide.chapters.first { $0.id == "plans" }
        XCTAssertNotNil(plans)
        XCTAssertTrue(plans!.blocks.contains(.planComparison))
    }

    /// Max must spell out its provider rates and typical cost before anyone buys it.
    func testMaxChapterExplainsCosts() throws {
        let max = try XCTUnwrap(Guide.chapters.first { $0.id == "max" })
        let text = max.blocks.map { "\($0)" }.joined()
        for needle in ["$8 per million", "$40 per million", "web search", "Spending cap", "$0.50"] {
            XCTAssertTrue(text.contains(needle), "Max chapter should mention \(needle)")
        }
    }

    func testMaxRigorPromptDemandsVerification() {
        let p = Investigator.systemPrompt(depth: .exhaustive, webSearch: true)
        XCTAssertTrue(p.contains("two independent checks"))
        XCTAssertTrue(p.contains("Couldn't verify"))
        XCTAssertTrue(p.contains("VERDICT:"))
    }

    /// Every tier must red-team the case, and each tier must ask for strictly more.
    func testEveryTierThinksLikeAnAttacker() {
        for depth in HuntDepth.allCases {
            let p = Investigator.systemPrompt(depth: depth, webSearch: true)
            XCTAssertTrue(p.contains("attacker_playbook"), "\(depth)")
            XCTAssertTrue(p.contains("Attack paths hunted"), "\(depth)")
            XCTAssertTrue(p.contains("at least \(depth.minimumPaths) attack paths"), "\(depth)")
        }
        let focused = Investigator.systemPrompt(depth: .focused, webSearch: true)
        let deep = Investigator.systemPrompt(depth: .deep, webSearch: true)
        let max = Investigator.systemPrompt(depth: .exhaustive, webSearch: true)
        XCTAssertFalse(focused.contains("what would I do next"))
        XCTAssertTrue(deep.contains("what would I do next"))
        XCTAssertFalse(deep.contains("slip past"))
        XCTAssertTrue(max.contains("slip past"))
        XCTAssertTrue(max.contains("full attack chain"))
    }

    func testProviderHuntDepthFollowsTier() {
        XCTAssertEqual(AIProviderKind.apple.huntDepth, .focused)
        XCTAssertEqual(AIProviderKind.anthropic.huntDepth, .deep)
        XCTAssertEqual(AIProviderKind.gemini.huntDepth, .deep)
        XCTAssertEqual(AIProviderKind.fable.huntDepth, .exhaustive)
        XCTAssertLessThan(HuntDepth.focused.toolBudget, HuntDepth.deep.toolBudget)
        XCTAssertLessThan(HuntDepth.deep.toolBudget, HuntDepth.exhaustive.toolBudget)
    }
}
