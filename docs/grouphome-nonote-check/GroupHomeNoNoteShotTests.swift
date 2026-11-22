import XCTest

/// Build 127 — group-home shift card without the per-resident "Add note" row.
/// Overlay harness, NOT referenced in the pbxproj (same pattern as
/// docs/work-groups-check): copy this file over
/// EVVMobileUITests/MyDocumentsShotTests.swift, start
///     EVV_MOBILE_TOKEN=<staging mv1 token for staff with an open home punch> python3 docs/grouphome-nonote-check/proxy.py 8766 &
/// run
///     xcodebuild test -project EVVMobile.xcodeproj -scheme EVVMobile \
///       -destination 'id=<sim>' -only-testing:EVVMobileUITests/GroupHomeNoNoteShotTests CODE_SIGNING_ALLOWED=NO
/// then restore the original file. Read-only: the proxy refuses every write.
/// Screenshots + accessibility trees land in /tmp/ghn_*.png|txt, assertions
/// in /tmp/ghn_results.txt.
final class GroupHomeNoNoteShotTests: XCTestCase {
    override func setUpWithError() throws { continueAfterFailure = true }

    func testHomeCardHasDailyRecordButNoResidentNote() throws {
        let app = XCUIApplication()
        app.launchEnvironment["EVV_BASE_URL"] = "http://127.0.0.1:8766/api"
        addUIInterruptionMonitor(withDescription: "Alerts") { alert in
            for t in ["Allow", "Don't Allow", "OK", "Allow While Using App"] { let b = alert.buttons[t]; if b.exists { b.tap(); return true } }
            return false
        }
        app.launch()
        app.tap()
        var results: [String] = []
        func shot(_ name: String) {
            try? app.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/ghn_\(name).png"))
            try? app.debugDescription.write(toFile: "/tmp/ghn_\(name).txt", atomically: true, encoding: .utf8)
        }
        func record(_ k: String, _ v: Bool) { results.append("\(k)=\(v)"); XCTAssertTrue(v, k) }

        let emailField = app.textFields["Email"].firstMatch
        if emailField.waitForExistence(timeout: 10) {
            emailField.tap(); emailField.typeText("staging-manager@example.invalid")
            let pw = app.secureTextFields["Password"].firstMatch
            if pw.waitForExistence(timeout: 5) { pw.tap(); pw.typeText("x") }
            app.buttons["Log In"].firstMatch.tap()
        }
        let daily = app.staticTexts["DAILY RECORD"].firstMatch
        var down = 0
        _ = daily.waitForExistence(timeout: 30)
        while !(daily.exists && daily.isHittable) && down < 10 { app.swipeUp(); down += 1; sleep(1) }
        sleep(2)
        shot("0_card")
        let tree = app.debugDescription
        record("group_home_card_present", app.staticTexts["Group home"].exists || tree.contains("Group home"))
        record("daily_record_header_present", daily.exists)
        record("document_row_present", tree.contains("Document"))
        record("no_resident_note_row", !tree.contains("resident note"))
        record("no_add_note_button", !tree.contains("Add note"))
        try? results.joined(separator: "\n").write(toFile: "/tmp/ghn_results.txt", atomically: true, encoding: .utf8)
    }
}
