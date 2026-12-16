import XCTest

/// End-to-end flows on a simulator or device. Network checks hit the real internet,
/// so scans take a few seconds; timeouts are generous.
final class AIShieldUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // Fresh onboarding, and the Free plan whatever this device has purchased (DEBUG builds only).
        app.launchArguments = ["-UITestReset", "-UITestPlan", "free"]
        app.launch()
    }

    func testOnboardingThenScanThenOpenFinding() {
        XCTAssertTrue(app.staticTexts["Spot attacks as they happen"].waitForExistence(timeout: 5))
        completeOnboarding()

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

    func testScanNowShowsSummaryCard() {
        skipOnboarding()
        let scanNow = app.buttons["Scan Now"]
        XCTAssertTrue(scanNow.waitForExistence(timeout: 60), "the initial scan did not finish")
        scanNow.tap()

        let summary = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'What we checked'")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 60), "Scan Now did not show a summary card")
        summary.tap()
        let checkedHTTPS = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'HTTPS interception'")).firstMatch
        XCTAssertTrue(checkedHTTPS.waitForExistence(timeout: 5))
    }

    func testAISettingsOpensPaywall() {
        skipOnboarding()
        app.tabBars.buttons["Settings"].tap()
        // A tap during the tab switch can be dropped (seen on device: the row was on screen but
        // nothing opened), so wait for Settings to settle and the row to be hittable first.
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let aiRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'AI Investigator'")).firstMatch
        waitUntilHittable(aiRow)
        aiRow.tap()
        let opened = app.navigationBars["AI Investigator"].waitForExistence(timeout: 5)
        if !opened { keepScreen("AI Investigator did not open") }
        XCTAssertTrue(opened, "tapping AI Investigator in Settings must open it")
        let claude = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Claude'")).firstMatch
        waitUntilHittable(claude)
        claude.tap()
        // The Close button is ours and always present; "Ultra & Max" is inside StoreKit's view,
        // which hides it when the App Store can't load products (as under xcodebuild test).
        let paywall = app.buttons["paywall.close"].waitForExistence(timeout: 10)
        if !paywall { add(XCTAttachment(screenshot: app.screenshot())) } // shows where the tap landed
        XCTAssertTrue(paywall, "on the Free plan, tapping Claude must open the paywall (the sheet never appeared)")
        // The sheet is open. Record, without failing, whether StoreKit loaded the plans: under
        // xcodebuild test it usually can't until the products exist in App Store Connect.
        let plansLoaded = app.staticTexts["Ultra & Max"].waitForExistence(timeout: 5)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = plansLoaded ? "Paywall with plans" : "Paywall open, StoreKit products unavailable"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// A tester's key "wouldn't save": Save stayed grey while the sharing switch was off. Save
    /// must be tappable, ask for consent, store the key and keep it across a relaunch.
    /// Uses a dummy Grok key (nothing is sent) and removes it at the end.
    func testProviderKeySavesAndSurvivesRelaunch() {
        app.terminate()
        app.launchArguments = ["-UITestReset", "-UITestPlan", "max"]
        app.launch()
        skipOnboarding()
        openAIInvestigator()
        let grok = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Grok'")).firstMatch
        // Grok sits near the end of the provider list, below the fold on a phone.
        for _ in 0..<6 where !(grok.exists && grok.isHittable) { app.swipeUp() }
        waitUntilHittable(grok)
        grok.tap()

        let keyField = app.secureTextFields["provider.key"]
        XCTAssertTrue(keyField.waitForExistence(timeout: 5), "the setup sheet did not open")
        keyField.tap()
        keyField.typeText("xai-uitest-0000000000")
        XCTAssertTrue(app.staticTexts["To save, agree to the terms in Your Data below."].waitForExistence(timeout: 3)
                      || app.descendants(matching: .any)["provider.agreeHint"].exists, "no hint pointing to the terms")
        // Use the in-form Save: on a real phone a Live Activity or banner from another app can
        // cover the navigation bar's Save. Close the keyboard, then drag the form up to it.
        for name in ["return", "Return", "done", "Done"] where app.keyboards.buttons[name].exists {
            app.keyboards.buttons[name].tap()
            break
        }
        let save = app.buttons["provider.save"]
        let window = app.windows.firstMatch
        for _ in 0..<8 where !(save.exists && save.isHittable) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
        if !(save.exists && save.isHittable) { keepScreen("In-form Save not reached") }
        tapWhenReady(save) // enabled with the sharing switch still off
        let agree = app.buttons.matching(NSPredicate(format: "label == 'Agree and Save'")).firstMatch // alerts list it twice
        let asked = agree.waitForExistence(timeout: 5)
        if !asked { keepScreen("No consent dialog after Save") }
        XCTAssertTrue(asked, "Save did not ask for consent")
        agree.tap()
        XCTAssertFalse(app.alerts["Couldn't Save"].waitForExistence(timeout: 2), "saving the key failed")

        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Grok' AND label CONTAINS 'Key saved'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "the Grok row does not show the saved key")

        app.terminate()
        app.launchArguments = ["-UITestPlan", "max"]
        app.launch()
        openAIInvestigator()
        for _ in 0..<6 where !(saved.exists && saved.isHittable) { app.swipeUp() }
        XCTAssertTrue(saved.waitForExistence(timeout: 5), "the key was lost after relaunching")

        // Clean up: remove the dummy key.
        saved.swipeLeft()
        tapWhenReady(app.buttons["Remove"])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Grok' AND NOT (label CONTAINS 'Key saved')")).firstMatch.waitForExistence(timeout: 5))
    }

    /// Alerts must be able to reach the customer: Settings shows the real iOS permission, and
    /// Send Test Alert puts a banner on screen while the app is open (no foreground delegate
    /// used to mean no banner at all).
    func testTestAlertShowsABannerWhileTheAppIsOpen() {
        skipOnboarding()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let on = app.descendants(matching: .any)["alerts.on"]
        let turnOn = app.buttons["alerts.turnOn"]
        let blocked = app.descendants(matching: .any)["alerts.blocked"]
        for _ in 0..<8 where !(on.exists || turnOn.exists || blocked.exists) { app.swipeUp() }
        XCTAssertTrue(on.exists || turnOn.exists || blocked.exists, "Settings doesn't show whether alerts can arrive")
        if blocked.exists {
            // Permission was turned off on this phone: the app says so; nothing else to test here.
            XCTAssertTrue(app.buttons["Open Settings"].exists)
            return
        }
        if turnOn.exists {
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            turnOn.tap()
            let allow = springboard.buttons["Allow"]
            if allow.waitForExistence(timeout: 5) { allow.tap() }
            XCTAssertTrue(on.waitForExistence(timeout: 5), "turning on alerts didn't take")
        }
        let send = app.buttons["alerts.test"]
        for _ in 0..<4 where !(send.exists && send.isHittable) { app.swipeUp() }
        tapWhenReady(send)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Test alert' OR label CONTAINS 'Alerts from AI Threat Scan are working'")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 8), "the test alert never appeared on screen")
    }

    /// On a paid plan the summary lists what that plan added (in red) above the free checks.
    func testPaidPlanSummaryListsItsChecksFirst() {
        app.terminate()
        app.launchArguments = ["-UITestReset", "-UITestPlan", "max"]
        app.launch()
        skipOnboarding()
        let scanNow = app.buttons["Scan Now"]
        XCTAssertTrue(scanNow.waitForExistence(timeout: 60), "the first scan did not finish")
        scanNow.tap()
        let summary = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'What we checked'")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 60))
        summary.tap()
        // Each row is one combined accessibility element; match on text inside it.
        let sweep = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Full banking sweep'")).firstMatch
        XCTAssertTrue(sweep.waitForExistence(timeout: 5), "the Ultra banking sweep isn't listed")
        let https = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Whether anyone is decrypting your secure connections'")).firstMatch
        for _ in 0..<4 where !https.exists { app.swipeUp() }
        XCTAssertTrue(https.exists)
        XCTAssertLessThan(sweep.frame.minY, https.frame.minY, "paid checks must come before the free ones")
    }

    private func openAIInvestigator() {
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let aiRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'AI Investigator'")).firstMatch
        waitUntilHittable(aiRow)
        aiRow.tap()
        XCTAssertTrue(app.navigationBars["AI Investigator"].waitForExistence(timeout: 5))
    }

    func testHistoryAndSettingsReachable() {
        skipOnboarding()
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 3))
        // The toggles sit below the plan and VPN sections, off screen on a phone.
        for _ in 0..<5 where !app.switches.firstMatch.isHittable { app.swipeUp() }
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 3))
    }

    func testTermsMustBeAcceptedBeforeContinuing() {
        let continueButton = app.buttons["onboarding.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5))
        // Tutorial pages up to the terms.
        while continueButton.waitForExistence(timeout: 2) { tapWhenReady(continueButton) }

        let accept = app.buttons["onboarding.accept"]
        let checkbox = app.buttons["onboarding.acceptTerms"]
        XCTAssertTrue(accept.waitForExistence(timeout: 3), "terms page did not appear")
        XCTAssertTrue(app.staticTexts["A clean result isn't a guarantee"].exists, "limitations are not shown")
        XCTAssertFalse(accept.isEnabled, "terms can be accepted without ticking the box")

        tapWhenReady(checkbox)
        XCTAssertTrue(accept.isEnabled)
        tapWhenReady(accept)
        XCTAssertTrue(app.buttons["onboarding.notNow"].waitForExistence(timeout: 3))
    }

    // MARK: Helpers

    /// Keeps a screenshot and the element tree in the result bundle, for failures on a device.
    private func keepScreen(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = name + " (elements)"
        tree.lifetime = .keepAlways
        add(tree)
    }

    /// Tutorial pages, the terms (ticks the box and accepts), then skips alerts. Every tap
    /// waits for its element, so page animations can't race the next tap.
    private func completeOnboarding() {
        let continueButton = app.buttons["onboarding.continue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 5), "onboarding did not start")
        while continueButton.waitForExistence(timeout: 2) { tapWhenReady(continueButton) }

        let checkbox = app.buttons["onboarding.acceptTerms"]
        XCTAssertTrue(checkbox.waitForExistence(timeout: 3), "terms page did not appear")
        tapWhenReady(checkbox)
        tapWhenReady(app.buttons["onboarding.accept"])

        let notNow = app.buttons["onboarding.notNow"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 3), "alerts page did not appear")
        tapWhenReady(notNow)
    }

    private func skipOnboarding() {
        if app.buttons["onboarding.continue"].waitForExistence(timeout: 3) { completeOnboarding() }
    }

    /// Waits until the element can receive a tap (on screen, not mid-animation).
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval = 5) {
        let ready = NSPredicate(format: "exists == true AND isHittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: ready, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, "\(element) never became hittable")
    }

    /// Waits until the element exists and is enabled, then taps it.
    private func tapWhenReady(_ element: XCUIElement, timeout: TimeInterval = 5) {
        // Not isHittable: tap() scrolls an off-screen element (the terms checkbox) into view itself.
        let ready = NSPredicate(format: "exists == true AND isEnabled == true")
        let expectation = XCTNSPredicateExpectation(predicate: ready, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, "\(element) never became tappable")
        element.tap()
    }
}
