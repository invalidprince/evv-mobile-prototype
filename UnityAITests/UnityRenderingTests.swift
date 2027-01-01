import XCTest
@testable import EVVMobile

// Unity AI (2027-01-01) — native rendering: GFM tables, answer/details split,
// nested lists, headings, decoding of optional answer/details fields.

final class UnityRenderingTests: XCTestCase {

    func testFixtureAClaimsReportParsesToNativeTable() {
        let parts = UnityAnswerSplit.split(UnityMarkdownFixtures.claimsReport)
        XCTAssertFalse(parts.answer.contains("unity:details"))
        XCTAssertFalse(parts.answer.contains("What I did"))
        XCTAssertTrue(parts.details.hasPrefix("**Plan**"))
        XCTAssertTrue(parts.details.contains("**What I did**"))

        let blocks = UnityMarkdown.blocks(parts.answer)
        XCTAssertFalse(UnityMarkdown.containsRawTable(blocks))
        let tables = blocks.compactMap { b -> ([String], [[String]])? in
            if case .table(let h, let r) = b { return (h, r) }; return nil
        }
        XCTAssertEqual(tables.count, 1)
        XCTAssertEqual(tables[0].0, ["Individual", "Service", "Units", "Billed", "Status"])
        XCTAssertEqual(tables[0].1.count, 5)
        XCTAssertEqual(tables[0].1[2], ["R. Lee", "Companion W1726", "36", "$698.40", "**Denied** — auth expired"])
        // Whole content (incl. marker) also parses cleanly and never shows the marker.
        let all = UnityMarkdown.blocks(UnityMarkdownFixtures.claimsReport)
        XCTAssertFalse(UnityMarkdown.containsRawTable(all))
        XCTAssertFalse(all.contains { if case .paragraph(let s) = $0 { return s.contains("<!--") }; return false })
        // Heading + numbered list with a nested bullet
        XCTAssertTrue(blocks.contains(.heading("Next steps", 3)))
        let numbered = blocks.compactMap { b -> [UnityListItem]? in if case .numbered(let l) = b { return l }; return nil }.first
        XCTAssertEqual(numbered?.map { $0.level }, [0, 0, 1])
    }

    func testFixtureBEmailTriageBulletsAndCode() {
        let parts = UnityAnswerSplit.split(UnityMarkdownFixtures.emailTriage)
        XCTAssertEqual(parts.details, "")
        let blocks = UnityMarkdown.blocks(parts.answer)
        let bullets = blocks.compactMap { b -> [UnityListItem]? in if case .bullet(let l) = b { return l }; return nil }.first
        XCTAssertEqual(bullets?.count, 5)
        XCTAssertEqual(bullets?.map { $0.level }, [0, 0, 1, 0, 0])
        XCTAssertTrue(blocks.contains { if case .code(let c, _) = $0 { return c.contains("Archived: 17") }; return false })
        XCTAssertFalse(UnityMarkdown.containsRawTable(blocks))
        let bold = UnityMarkdown.inline("**Tracy Green** — x")
        XCTAssertEqual(String(bold.characters), "Tracy Green — x")
        XCTAssertTrue(bold.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true })
        let link = UnityMarkdown.inline("see https://fbhi.freshdesk.com/a/tickets ok")
        XCTAssertTrue(link.runs.contains { $0.link != nil })
    }

    func testLegacyTailWithoutMarker() {
        let parts = UnityAnswerSplit.split(UnityMarkdownFixtures.legacyNoMarker)
        XCTAssertEqual(parts.answer, "J. Doe has **two visits** on Thursday.")
        XCTAssertTrue(parts.details.hasPrefix("**What I did**"))
        XCTAssertTrue(parts.details.contains("Sources:"))
        let p2 = UnityAnswerSplit.split("Answer.\n\n## Sources\n- [a](https://a.com)")
        XCTAssertEqual(p2.answer, "Answer.")
        XCTAssertTrue(p2.details.contains("[a](https://a.com)"))
        // No tail → untouched; tail-only → shown as answer (never an empty bubble)
        XCTAssertEqual(UnityAnswerSplit.split("Just an answer").details, "")
        XCTAssertEqual(UnityAnswerSplit.split("**Plan**\n- x").answer, "**Plan**\n- x")
    }

    func testTableVariants() {
        // No outer pipes, escaped pipe, 2-column metric table
        let b = UnityMarkdown.blocks("Metric | Value\n--- | ---:\nVisits | 42\nA \\| B | 1")
        XCTAssertEqual(b, [.table(headers: ["Metric", "Value"], rows: [["Visits", "42"], ["A | B", "1"]])])
        // Short rows padded
        let c = UnityMarkdown.blocks("|a|b|c|\n|-|-|-|\n|1|2|")
        XCTAssertEqual(c, [.table(headers: ["a", "b", "c"], rows: [["1", "2", ""]])])
        // Mismatched delimiter → not a table; containsRawTable flags raw pipes
        let d = UnityMarkdown.blocks("| a | b |\n|---|")
        XCTAssertTrue(UnityMarkdown.containsRawTable(d))
        // "---" under text is still a rule
        XCTAssertEqual(UnityMarkdown.blocks("hello\n\n---"), [.paragraph("hello"), .rule])
        XCTAssertTrue(UnityMarkdown.isNumeric("$4,380.00"))
        XCTAssertTrue(UnityMarkdown.isNumeric("**42**"))
        XCTAssertFalse(UnityMarkdown.isNumeric("Paid"))
    }

    func testHeadingsRequireSpace() {
        XCTAssertEqual(UnityMarkdown.blocks("# A\n## B\n### C"), [.heading("A", 1), .heading("B", 2), .heading("C", 3)])
        XCTAssertEqual(UnityMarkdown.blocks("#hashtag"), [.paragraph("#hashtag")])
    }

    func testDecodesOptionalAnswerDetails() throws {
        let json = #"{"messages":[{"id":1,"role":"assistant","content":"A\n\n<!--unity:details-->\n\nD","answer":"A","details":"**What I did**\n- x"},{"id":2,"role":"assistant","content":"old"}]}"#
        let r = try JSONDecoder().decode(UAMessagesResponse.self, from: Data(json.utf8))
        XCTAssertEqual(r.messages[0].answer, "A")
        let split = UnityAnswerSplit.split(r.messages[0].displayContent)
        XCTAssertEqual(split.answer, "A")
        XCTAssertEqual(split.details, "**What I did**\n- x")
        XCTAssertNil(r.messages[1].answer)
        XCTAssertEqual(r.messages[1].displayContent, "old")

        let fin = UAFinalEvent(payload: .object(["text": .string("A\n\n<!--unity:details-->\n\nD"), "answer": .string("A"), "details": .string("D")]))
        XCTAssertEqual(UnityAnswerSplit.split(fin.displayContent!).details, "D")
        let old = UAFinalEvent(payload: .object(["text": .string("plain")]))
        XCTAssertEqual(old.displayContent, "plain")
    }
}
