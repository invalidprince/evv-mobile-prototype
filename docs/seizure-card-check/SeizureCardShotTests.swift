import XCTest

/// Build 129 — Today-tab Seizure Log card. Overlay harness, NOT in the pbxproj
/// (same pattern as docs/grouphome-nonote-check): copy over
/// EVVMobileUITests/MyDocumentsShotTests.swift, start docs/seizure-card-check/proxy.py,
/// run with -only-testing:EVVMobileUITests/SeizureCardShotTests, restore the file.
/// SEIZURE_EXPECT=card  → staff with individuals today: card, client row, plan badge,
///                        tap → signed-in web form, "My logs" → logs page.
/// SEIZURE_EXPECT=hidden → enabled persona with NO individuals today: card absent
///                        (matches the eMAR card's empty behaviour).
/// Screens/trees → /tmp/scc_<tag>_*.png|txt, assertions → /tmp/scc_<tag>_results.txt.
final class SeizureCardShotTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = true }

    func testSeizureCard() throws {
        let env = ProcessInfo.processInfo.environment
        let expect = env["SEIZURE_EXPECT"] ?? (FileManager.default.fileExists(atPath: "/tmp/scc_expect_hidden") ? "hidden" : "card")
        let tag = expect
        let app = XCUIApplication()
        app.launchEnvironment["EVV_BASE_URL"] = "http://127.0.0.1:8767/api"
        addUIInterruptionMonitor(withDescription: "Alerts") { alert in
            for t in ["Allow", "Don't Allow", "OK", "Allow While Using App", "Not Now"] { let b = alert.buttons[t]; if b.exists { b.tap(); return true } }
            return false
        }
        app.launch()
        app.tap()
        var results: [String] = []
        func shot(_ name: String) {
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/scc_\(tag)_\(name).png"))
            try? app.debugDescription.write(toFile: "/tmp/scc_\(tag)_\(name).txt", atomically: true, encoding: .utf8)
        }
        func record(_ k: String, _ v: Bool) { results.append("\(k)=\(v)"); XCTAssertTrue(v, k) }
        defer { try? results.joined(separator: "\n").write(toFile: "/tmp/scc_\(tag)_results.txt", atomically: true, encoding: .utf8) }

        let emailField = app.textFields["Email"].firstMatch
        if emailField.waitForExistence(timeout: 10) {
            emailField.tap(); emailField.typeText("staging-staff@example.invalid")
            let pw = app.secureTextFields["Password"].firstMatch
            if pw.waitForExistence(timeout: 5) { pw.tap(); pw.typeText("x") }
            app.buttons["Log In"].firstMatch.tap()
        }
        let card = app.descendants(matching: .any)["seizureLogCard"].firstMatch
        if expect == "hidden" {
            _ = app.staticTexts["Today"].firstMatch.waitForExistence(timeout: 20)
            sleep(8)
            var down = 0
            while !card.exists && down < 4 { app.swipeUp(); down += 1; sleep(1) }
            shot("0_today")
            record("card_hidden_when_no_individuals", !card.exists && !app.debugDescription.contains("Seizure Log"))
            return
        }
        var down = 0
        _ = card.waitForExistence(timeout: 30)
        let screenH = app.windows.firstMatch.frame.height
        while card.exists && card.frame.maxY > screenH - 110 && down < 10 { app.swipeUp(velocity: .slow); down += 1; sleep(1) }
        sleep(1)
        shot("0_today")
        let tree = app.debugDescription
        record("card_present", card.exists)
        record("title_present", tree.contains("Seizure Log"))
        record("plan_badge_present", tree.contains("Action plan") || tree.contains("No action plan"))
        record("my_logs_present", app.buttons["seizureLogMyLogs"].exists)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'seizureLogClient_'")).firstMatch
        record("client_row_present", row.exists)
        if row.exists {
            row.tap()
            sleep(18)
            shot("1_form")
            let done = app.buttons["Done"].firstMatch
            if done.waitForExistence(timeout: 5) { done.tap() } else { app.swipeDown(velocity: .fast) }
            sleep(3)
        }
        let logs = app.buttons["seizureLogMyLogs"].firstMatch
        if logs.waitForExistence(timeout: 10) {
            logs.tap()
            sleep(9)
            shot("2_logs")
        }
    }
}
