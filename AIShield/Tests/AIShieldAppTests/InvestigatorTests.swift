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
        XCTAssertTrue(Investigator.systemPrompt(webSearch: false, onDevice: true).contains("untrusted"))
    }

    func testWebSearchInstructionOnlyWhenSupported() {
        XCTAssertTrue(Investigator.systemPrompt(webSearch: true, onDevice: false).contains("Search the web"))
        XCTAssertFalse(Investigator.systemPrompt(webSearch: false, onDevice: true).contains("Search the web"))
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
