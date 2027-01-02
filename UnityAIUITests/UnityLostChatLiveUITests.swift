import XCTest

// Build 142 — lost-chat regression (Nick, TestFlight build 51, 2027-01-02:
// "I went into a chat and then I went back and there's nothing in there").
// Runs against the REAL server with a test account passed through the
// environment (UNITYAI_TEST_EMAIL / UNITYAI_TEST_PASSWORD, consumed by the
// DEBUG+simulator sign-in hook in LoginView). Skipped when the env is absent,
// so Xcode Cloud never needs credentials. Optional UNITYAI_TEST_SHOTS = a
// directory to drop PNG screenshots into (proof for the lane report).
final class UnityLostChatLiveUITests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = false }

    private var creds: (String, String)? {
        let e = ProcessInfo.processInfo.environment
        guard let u = e["UNITYAI_TEST_EMAIL"], let p = e["UNITYAI_TEST_PASSWORD"], !u.isEmpty, !p.isEmpty else { return nil }
        return (u, p)
    }

    private func launch(_ creds: (String, String)) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["UNITYAI_TEST_EMAIL"] = creds.0
        app.launchEnvironment["UNITYAI_TEST_PASSWORD"] = creds.1
        app.launch()
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let a = XCTAttachment(data: png, uniformTypeIdentifier: "public.png"); a.name = name; a.lifetime = .keepAlways; add(a)
        if let dir = ProcessInfo.processInfo.environment["UNITYAI_TEST_SHOTS"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    private func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let b = app.tabBars.buttons[name]
        if b.exists { return b }
        return app.buttons[name].firstMatch
    }

    private func transcriptHas(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 20) -> Bool {
        let p = NSPredicate(format: "label CONTAINS[c] %@", text)
        return app.staticTexts.matching(p).firstMatch.waitForExistence(timeout: timeout)
    }

    func testLiveHistorySurvivesTabSwitchAndRelaunch() throws {
        guard let creds else { throw XCTSkip("UNITYAI_TEST_EMAIL/PASSWORD not set") }
        var app = launch(creds)
        XCTAssertTrue(tab(app, "Unity").waitForExistence(timeout: 40), "signed in → Unity tab bar")
        shot(app, "01-signed-in")

        // Make sure there is at least one message in the current chat.
        let marker = "lostchat-\(Int(Date().timeIntervalSince1970))"
        if !transcriptHas(app, "lostchat-", timeout: 8) {
            let input = app.textViews["unity.input"].exists ? app.textViews["unity.input"] : app.textFields["unity.input"]
            XCTAssertTrue(input.waitForExistence(timeout: 10))
            input.tap(); input.typeText("Reply with exactly the word pong. Marker \(marker)")
            app.buttons["unity.send"].tap()
            XCTAssertTrue(transcriptHas(app, marker, timeout: 10), "user bubble should render")
            _ = transcriptHas(app, "pong", timeout: 90)
        }
        shot(app, "02-chat-with-history")

        // Chats tab → open the chat → Tasks → back to Unity.
        tab(app, "Chats").tap(); sleep(2)
        shot(app, "03-chats-list")
        // The chat we just used is titled by the server ("Pong marker …"); tap its row.
        let byTitle = NSPredicate(format: "label CONTAINS[c] 'pong' OR label CONTAINS[c] 'lostchat' OR label CONTAINS[c] 'marker'")
        let row = app.descendants(matching: .any).matching(byTitle).allElementsBoundByIndex.first(where: { $0.isHittable && $0.elementType != .staticText }) ?? app.staticTexts.matching(byTitle).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "Chats tab lists the past conversation")
        row.tap()
        XCTAssertTrue(transcriptHas(app, "lostchat-", timeout: 15), "opening a chat from Chats shows its history")
        shot(app, "04-opened-from-chats")

        tab(app, "Tasks").tap(); sleep(1)
        tab(app, "Chats").tap(); sleep(1)
        tab(app, "Unity").tap()
        XCTAssertFalse(app.otherElements["unity.empty"].waitForExistence(timeout: 3), "came back to Unity: must NOT be the empty start screen")
        XCTAssertTrue(transcriptHas(app, "lostchat-", timeout: 10), "history still there after tab round-trip")
        shot(app, "05-back-on-unity")

        // The accidental tap Nick hit: compose. It is now a local draft with a way back,
        // and it must not create an empty conversation in the Chats list.
        let compose = app.buttons["unity.newchat"].firstMatch
        XCTAssertTrue(compose.waitForExistence(timeout: 5), "compose button (top-right)")
        compose.tap(); sleep(1)
        shot(app, "05a-after-compose")
        XCTAssertTrue(app.staticTexts["Ask Unity anything"].waitForExistence(timeout: 5), "compose shows the start screen (draft)")
        let back = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'unity.empty.back' OR label BEGINSWITH 'Back to'")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "…with a Back-to-last-chat pill")
        shot(app, "05b-draft-with-back")
        back.tap()
        XCTAssertTrue(transcriptHas(app, "lostchat-", timeout: 10), "Back restores the chat and its history")
        tab(app, "Chats").tap(); sleep(1)
        XCTAssertFalse(app.staticTexts["Untitled chat"].exists, "no empty untitled chat was created")
        shot(app, "05c-chats-no-empty-row")
        tab(app, "Unity").tap()

        // Kill + relaunch: last conversation reopens with history.
        app.terminate()
        app = launch(creds)
        XCTAssertTrue(tab(app, "Unity").waitForExistence(timeout: 40))
        XCTAssertFalse(app.otherElements["unity.empty"].waitForExistence(timeout: 5), "relaunch must NOT be the empty start screen")
        XCTAssertTrue(transcriptHas(app, "lostchat-", timeout: 20), "history restored after relaunch")
        shot(app, "06-after-relaunch")
    }
}
