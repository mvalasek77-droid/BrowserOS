import XCTest

/// Real App Store screenshots: the app runs a real scan on a 6.9" simulator and each screen is
/// saved as a named attachment ("01-scan", ...). Not part of the regular test run; the
/// Screenshots scheme and .github/workflows/app-store-screenshots.yml run it.
/// A screen that can't be reached is skipped with a reason, so the others are still taken.
final class AppStoreScreenshots: XCTestCase {
    private var app: XCUIApplication!

    /// The sample from APP_REVIEW_NOTES.md.
    private let scamSample = "Your Apple ID is locked. Verify now at https://apple-giftcard-verify.top/redeem"

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // Allow the local network prompt (DNS Deep Dive) if the simulator shows one.
        addUIInterruptionMonitor(withDescription: "System alert") { alert in
            for title in ["Allow", "OK"] where alert.buttons[title].exists {
                alert.buttons[title].tap()
                return true
            }
            return false
        }
    }

    private func launch(plan: String, extra: [String] = []) {
        app.launchArguments = ["-UITestReset", "-UITestPlan", plan] + extra
        app.launch()
        skipOnboarding()
    }

    func test01Scan() {
        launch(plan: "max")
        XCTAssertTrue(waitForVerdict(), "the first scan never produced a verdict")
        sleep(1)
        snap("01-scan")
    }

    func test02MessageCheck() {
        // No automatic AI investigation: the simulator has no Apple Intelligence, so its card
        // would sit on "Reading the case…" in the shot.
        launch(plan: "max", extra: ["-ai.autoInvestigate", "NO"])
        app.tabBars.buttons["Check Message"].tap()
        let editor = app.textViews["Message to check"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(scamSample)
        app.buttons["Done"].tap()
        app.buttons["Analyze"].tap()
        XCTAssertTrue(app.staticTexts["Likely scam"].waitForExistence(timeout: 5))
        sleep(1)
        snap("02-message-check")
    }

    func test03ScanSummary() {
        launch(plan: "max")
        XCTAssertTrue(waitForVerdict(), "the first scan never produced a verdict")
        let summary = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'What we checked'")).firstMatch
        if !summary.waitForExistence(timeout: 10) {
            let scanNow = app.buttons["Scan Now"]
            XCTAssertTrue(scanNow.waitForExistence(timeout: 30))
            scanNow.tap()
        }
        XCTAssertTrue(summary.waitForExistence(timeout: 90), "no summary card")
        summary.tap() // scrolls it into view first
        sleep(2)
        snap("03-scan-summary")
    }

    func test04DNSDeepDive() throws {
        launch(plan: "max")
        openSettings()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'DNS Deep Dive'")).firstMatch
        scrollTo(row)
        row.tap()
        let start = app.buttons["Start deep dive"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        app.navigationBars.firstMatch.tap() // lets the interruption monitor answer a local network prompt
        // The button comes back when the run is over. Some simulators never finish it
        // (no local network); skip rather than fail, the other shots still count.
        guard start.waitForExistence(timeout: 180) else { throw XCTSkip("the deep dive did not finish on this simulator") }
        sleep(1)
        snap("04-dns-deep-dive")
        app.swipeUp()
        sleep(1)
        snap("04b-dns-deep-dive-details")
    }

    func test05PlansAndTests() {
        launch(plan: "max")
        openSettings()
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'What Each Plan Tests'")).firstMatch
        scrollTo(row)
        row.tap()
        sleep(2)
        snap("05-plans-and-tests")
    }

    func test06Paywall() {
        launch(plan: "free")
        openSettings()
        let get = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Get Ultra or Max'")).firstMatch
        tapWhenReady(get, timeout: 10) // tap() scrolls it into view
        XCTAssertTrue(app.buttons["paywall.close"].waitForExistence(timeout: 10), "the paywall did not open")
        // Prices come from StoreKit. Without products the sheet says so, and the name tells.
        let plansLoaded = app.staticTexts["Ultra & Max"].waitForExistence(timeout: 10)
        sleep(1)
        snap(plansLoaded ? "06-paywall" : "06-paywall-NO-PRICES")
    }

    // MARK: Helpers

    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func waitForVerdict() -> Bool {
        let verdicts = ["No attack detected", "Elevated risk", "Possible active attack"].map { app.staticTexts[$0] }
        let deadline = Date().addingTimeInterval(120)
        while Date() < deadline {
            if verdicts.contains(where: \.exists) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        return false
    }

    private func openSettings() {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    private func scrollTo(_ element: XCUIElement) {
        for _ in 0..<6 where !(element.exists && element.isHittable) { app.swipeUp() }
        waitUntilHittable(element)
    }

    private func skipOnboarding() {
        let continueButton = app.buttons["onboarding.continue"]
        guard continueButton.waitForExistence(timeout: 5) else { return }
        while continueButton.waitForExistence(timeout: 2) { tapWhenReady(continueButton) }
        tapWhenReady(app.buttons["onboarding.acceptTerms"])
        tapWhenReady(app.buttons["onboarding.accept"])
        tapWhenReady(app.buttons["onboarding.notNow"])
    }

    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 10) {
        let ready = NSPredicate(format: "exists == true AND isHittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: ready, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, "\(element) never became hittable")
    }

    private func tapWhenReady(_ element: XCUIElement, timeout: TimeInterval = 5) {
        let ready = NSPredicate(format: "exists == true AND isEnabled == true")
        let expectation = XCTNSPredicateExpectation(predicate: ready, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, "\(element) never became tappable")
        element.tap()
    }
}
