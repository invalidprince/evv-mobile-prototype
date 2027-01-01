import XCTest

// Unity AI (2027-01-01) — UI smoke for the staging target. Runs signed-out (no
// credentials are ever collected): proves the app launches as "Unity AI", shows
// Google sign-in only (no email/password form), and does not expose the old EVV
// home. Authenticated flows are exercised manually on device via TestFlight.

final class UnityAIUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    func testLaunchShowsUnityAIGoogleSignInOnly() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Unity AI"].waitForExistence(timeout: 15), "login title should be Unity AI")
        XCTAssertTrue(app.staticTexts["Your Unity assistant — full thinking power, signed in as you"].exists)
        let google = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Google'")).firstMatch
        XCTAssertTrue(google.waitForExistence(timeout: 5), "Google sign-in button should be present")
        XCTAssertTrue(google.isEnabled, "Google button enabled ⇒ client id configured")
        XCTAssertFalse(app.secureTextFields.firstMatch.exists, "no password field in Unity AI")
        XCTAssertFalse(app.buttons["Sign In"].exists, "no email/password sign-in")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "no EVV tab bar")
        XCTAssertFalse(app.staticTexts["My Day"].exists)
    }

    func testPreviewTranscriptRendersMarkdownProposalAndAsk() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-unityai-preview"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Unity AI"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'two visits'")).firstMatch.waitForExistence(timeout: 5), "markdown renders")
        XCTAssertTrue(app.staticTexts["visit 123: 08:00 → 09:00"].exists, "code block renders")
        XCTAssertTrue(app.buttons["Confirm"].exists || app.buttons["unity.proposal.confirm"].exists, "server-driven Confirm button")
        XCTAssertTrue(app.buttons["Decline"].exists || app.buttons["unity.proposal.reject"].exists, "server-driven Decline button")
        XCTAssertTrue(app.staticTexts["Should I also notify M. Smith?"].exists, "ask_user card")
        XCTAssertTrue(app.buttons["Yes"].exists && app.buttons["No"].exists, "ask_user choices")
        XCTAssertTrue(app.staticTexts["Waiting for your confirmation"].exists, "parked run status")
        XCTAssertTrue(app.buttons["unity.send"].exists, "composer present (typing stays enabled while parked)")
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }
}
