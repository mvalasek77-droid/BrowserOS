import XCTest

/// End-to-end flows on a simulator or device. Network checks hit the real internet,
/// so scans take a few seconds; timeouts are generous.
final class AIShieldUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-UITestReset"]
        app.launch()
    }

    func testOnboardingThenScanThenOpenFinding() {
        // Onboarding: three pages, skip alerts.
        XCTAssertTrue(app.staticTexts["Spot attacks as they happen"].waitForExistence(timeout: 5))
        app.buttons["Continue"].tap()
        app.buttons["Continue"].tap()
        app.buttons["Not Now"].tap()

        // First scan starts automatically and finishes with a verdict.
        let verdicts = ["No attack detected", "Elevated risk", "Possible active attack"]
        let verdict = verdicts.lazy.map { self.app.staticTexts[$0] }
        let deadline = Date().addingTimeInterval(45)
        while Date() < deadline && !verdict.contains(where: \.exists) { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
        XCTAssertTrue(verdict.contains(where: \.exists), "scan never produced a verdict")

        // Open the first finding and come back.
        let firstFinding = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'OK:' OR label BEGINSWITH 'Info:' OR label BEGINSWITH 'Warning:' OR label BEGINSWITH 'Critical:'")).firstMatch
        XCTAssertTrue(firstFinding.waitForExistence(timeout: 5))
        firstFinding.tap()
        XCTAssertTrue(app.staticTexts["Check"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
    }

    func testMessageCheckFlagsScam() {
        skipOnboarding()
        app.tabBars.buttons["Check Message"].tap()
        let editor = app.textViews["Message to check"]
        XCTAssertTrue(editor.waitForExistence(timeout: 3))
        editor.tap()
        editor.typeText("Hi mom, it's me, I lost my phone. Need $500 in gift cards urgently. Don't tell dad.")
        app.buttons["Done"].tap()
        app.buttons["Analyze"].tap()
        XCTAssertTrue(app.staticTexts["Likely scam"].waitForExistence(timeout: 3))

        app.buttons["Clear"].tap()
        XCTAssertFalse(app.staticTexts["Likely scam"].exists)
        XCTAssertFalse(app.buttons["Analyze"].isEnabled)
    }

    func testHistoryAndSettingsReachable() {
        skipOnboarding()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 3))
    }

    private func skipOnboarding() {
        if app.buttons["Continue"].waitForExistence(timeout: 3) {
            app.buttons["Continue"].tap()
            app.buttons["Continue"].tap()
            app.buttons["Not Now"].tap()
        }
    }
}
