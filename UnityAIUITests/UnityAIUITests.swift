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
        // Build 139: the Unity tab bar (Chats · Unity · Tasks), not the EVV one.
        XCTAssertFalse(app.tabBars.buttons["Today"].exists, "no EVV tab bar")
    }

    /// Rendering regression (UnityMarkdownFixtures): the claims table renders as
    /// native cards (no raw pipes), the Plan/What I did/Sources tail is hidden
    /// behind a Details chip, and the sheet shows Sources as links.
    func testFixtureTableAndDetailsDrawer() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-unityai-preview", "-unityai-fixtures"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Unity AI"].waitForExistence(timeout: 15))
        let transcript = app.scrollViews["unity.transcript"].firstMatch
        let rawPipe = NSPredicate(format: "label BEGINSWITH '|' OR label CONTAINS '|---'")
        let title = app.staticTexts["R. Lee"]
        for _ in 0..<6 where !title.isHittable { (transcript.exists ? transcript : app).swipeDown() }
        XCTAssertTrue(title.waitForExistence(timeout: 5), "table row card title renders")
        XCTAssertTrue(app.staticTexts["$698.40"].exists, "table value renders as its own text")
        XCTAssertEqual(app.staticTexts.matching(rawPipe).count, 0, "no raw pipe-table text")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'What I did' OR label CONTAINS 'unity:details'")).count, 0,
                       "details tail hidden from the bubble")
        Self.saveShot(app, "unity-fixture-table")
        let chip = app.buttons["unity.details.chip"].firstMatch
        for _ in 0..<6 where !chip.isHittable { (transcript.exists ? transcript : app).swipeUp() }
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "Details chip present")
        chip.tap()
        XCTAssertTrue(app.staticTexts["How I got this"].waitForExistence(timeout: 5), "details sheet title")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'What I did'")).firstMatch.exists)
        XCTAssertTrue(app.links["Claims report — Dec 2026"].exists || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Claims report'")).firstMatch.exists,
                      "source link renders")
        Self.saveShot(app, "unity-fixture-details")
    }

    /// Build 139: native 3-tab container. Unity (center) is selected by
    /// default; tapping Tasks shows the Tasks screen; Chats lists conversations.
    func testThreeTabsUnityDefaultAndTasksScreen() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-unityai-preview"]
        app.launch()
        let bar = app.tabBars.firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 15), "tab bar present")
        let chats = bar.buttons["Chats"], unity = bar.buttons["Unity"], tasks = bar.buttons["Tasks"]
        XCTAssertTrue(chats.exists, "Chats tab")
        XCTAssertTrue(unity.exists, "Unity tab")
        XCTAssertTrue(tasks.exists, "Tasks tab")
        XCTAssertEqual(bar.buttons.count, 3, "exactly three tabs")
        XCTAssertTrue(unity.isSelected, "Unity is the default tab")
        XCTAssertTrue(app.staticTexts["Unity AI"].waitForExistence(timeout: 5), "Unity chat is showing")
        Self.saveShot(app, "unity-tabs-home")

        tasks.tap()
        XCTAssertTrue(tasks.isSelected)
        XCTAssertTrue(app.navigationBars["Tasks"].waitForExistence(timeout: 5), "Tasks screen title")
        XCTAssertTrue(app.staticTexts["Recurring"].exists || app.staticTexts["RECURRING"].exists, "Recurring section")
        XCTAssertTrue(app.staticTexts["Morning claims summary"].exists, "preview schedule row")
        XCTAssertTrue(app.buttons["unity.task.s1.pause"].exists, "pause action on an active schedule")
        Self.saveShot(app, "unity-tabs-tasks")

        chats.tap()
        XCTAssertTrue(app.navigationBars["Chats"].waitForExistence(timeout: 5), "Chats screen title")
        // Build 142: the Chats list no longer has a "New chat" row — compose on the Unity tab is the only way to start one.
        XCTAssertFalse(app.buttons["unity.chats.new"].exists, "no New chat row in the Chats list")
        Self.saveShot(app, "unity-tabs-chats")
    }

    /// Build 140: the v0.4.906 briefing (legacy "Connect … Settings → Unity") renders
    /// as the plain access request with a "Give access" button and an "Open task"
    /// chip; Open task lands on Tasks with the run highlighted; Settings has the
    /// Unity → "Google Calendar access — Give access" row. No "connect" wording.
    func testBriefingGiveAccessOpenTaskAndSettingsRow() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-unityai-preview", "-unityai-briefing"]
        app.launch()
        // First boot asks for notification permission (system alert) — dismiss it so
        // nothing covers the briefing or the menu.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow", "Don’t Allow", "Don't Allow"] where springboard.buttons[label].waitForExistence(timeout: label == "Allow" ? 6 : 1) {
            springboard.buttons[label].tap(); break
        }
        let sentence = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Please give me access to your Google Calendar so I can find times that work.'")).firstMatch
        XCTAssertTrue(sentence.waitForExistence(timeout: 15), "plain access request in the bubble")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'connect' OR label CONTAINS 'Settings → Unity'")).count, 0, "no connect wording")
        let give = app.buttons["unity.option.grant_access"]
        XCTAssertTrue(give.waitForExistence(timeout: 5), "Give access button")
        XCTAssertTrue(give.label.contains("Give access"))
        XCTAssertEqual(app.buttons.matching(identifier: "unity.option.grant_access").count, 1, "exactly one Give access")
        let openTask = app.buttons["unity.option.open_task.88"]
        XCTAssertTrue(openTask.exists, "Open task chip")
        Self.saveShot(app, "unity-v140-briefing-give-access")

        openTask.tap()
        XCTAssertTrue(app.tabBars.firstMatch.buttons["Tasks"].isSelected, "switched to Tasks")
        XCTAssertTrue(app.staticTexts["Schedule the SSB EHR meeting"].waitForExistence(timeout: 5), "waiting task row")
        XCTAssertTrue(app.otherElements["unity.task.highlighted"].exists || app.cells.containing(.any, identifier: "unity.task.highlighted").count > 0
                      || app.descendants(matching: .any)["unity.task.highlighted"].exists, "run highlighted")
        Self.saveShot(app, "unity-v140-tasks-highlight")

        app.tabBars.firstMatch.buttons["Unity"].tap()
        app.buttons["unity.menu"].tap()
        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.staticTexts["Google Calendar access"].waitForExistence(timeout: 5), "Unity → Google Calendar access row")
        XCTAssertTrue(app.buttons["unity.settings.calendar.give"].exists, "Give access in Settings")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] 'connect'")).count, 0, "no connect wording in Settings")
        Self.saveShot(app, "unity-v140-settings-calendar-access")
    }

    /// Best-effort screenshot to /tmp on the simulator host (ignored on device).
    private static func saveShot(_ app: XCUIApplication, _ name: String) {
        let shot = app.screenshot()
        let att = XCTAttachment(screenshot: shot); att.name = name; att.lifetime = .keepAlways
        XCTContext.runActivity(named: name) { $0.add(att) }
        try? shot.pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/\(name).png"))
    }
}
