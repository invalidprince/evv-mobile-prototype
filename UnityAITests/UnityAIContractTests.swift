import XCTest
@testable import EVVMobile

// Unity AI (2027-01-01) — API-contract tests. The fixtures are verbatim bodies
// captured from the STAGING /ai router (evv-poc v0.4.896) plus the shapes the
// dashboard bubble (public/js/ai-assistant.js) consumes, so a server change that
// breaks the phone shows up here before it shows up on a device.

final class UnityAIContractTests: XCTestCase {

    private func decode<T: Decodable>(_ t: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    // MARK: Captured from staging 2027-01-01 (POST /ai/chat, agent fast path, 200)

    func testChatFastPathDecodesRunAndMessage() throws {
        let json = """
        {"conversation_id":158,"message":{"role":"assistant","content":"[STAGING] AI disabled — this is a staging environment; no request was sent to the model."},"is_new":true,"attachments":[],"title":"What is today's date? Reply in one short sentence. Do not","agent":true,"run":{"id":42,"conversation_id":158,"status":"succeeded","plan":null,"error":null,"cancel_requested":false,"usage":{"model_calls":1,"tool_calls":0},"step_count":1,"write_count":0,"created_at":"2027-01-01 15:25:11","finished_at":"2027-01-01 15:25:11","mine":true},"proposals":[]}
        """
        let r = try decode(UAChatResponse.self, json)
        XCTAssertEqual(r.conversation_id, 158)
        XCTAssertEqual(r.agent, true)
        XCTAssertEqual(r.message?.role, "assistant")
        XCTAssertTrue(r.message!.content.contains("STAGING"))
        XCTAssertEqual(r.run?.status, "succeeded")
        XCTAssertTrue(r.run!.isTerminal)
        XCTAssertFalse(r.run!.isParked)
        XCTAssertEqual(r.proposals?.count, 0)
        XCTAssertNil(r.run_id)
    }

    func testChatQueuedPath202() throws {
        let json = #"{"conversation_id":160,"run_id":77,"status":"queued","is_new":false,"agent":true}"#
        let r = try decode(UAChatResponse.self, json)
        XCTAssertEqual(r.run_id, 77)
        XCTAssertEqual(r.status, "queued")
        XCTAssertNil(r.message)
    }

    func testLegacyNonAgentChatShapeStillDecodes() throws {
        // Users without canUseUnityAgent get the legacy loop: no agent/run fields.
        let json = #"{"conversation_id":3,"message":{"role":"assistant","content":"Hi"},"is_new":false,"attachments":[]}"#
        let r = try decode(UAChatResponse.self, json)
        XCTAssertNil(r.agent)
        XCTAssertNil(r.run)
        XCTAssertEqual(r.message?.content, "Hi")
    }

    // MARK: Conversations / messages (captured)

    func testConversationsList() throws {
        let json = #"{"conversations":[{"id":158,"title":"What is today's date?","created_at":"2027-01-01 15:25:11","updated_at":"2027-01-01 15:25:11"},{"id":157,"title":null,"created_at":"2027-01-01 15:24:00","updated_at":"2027-01-01 15:24:00"}]}"#
        let r = try decode(UAConversationsResponse.self, json)
        XCTAssertEqual(r.conversations.map { $0.id }, [158, 157])
        XCTAssertNil(r.conversations[1].title)
    }

    func testMessagesPage() throws {
        let json = #"{"conversation":{"id":158,"title":"T"},"messages":[{"id":900,"role":"user","content":"hi","created_at":"2027-01-01 15:25:11","attachments":[]},{"id":901,"role":"assistant","content":"**hello**","created_at":"2027-01-01 15:25:12","attachments":[{"id":5,"filename":"a.pdf","mime":"application/pdf"}]}]}"#
        let r = try decode(UAMessagesResponse.self, json)
        XCTAssertEqual(r.messages.count, 2)
        XCTAssertEqual(r.messages[1].attachments?.first?.filename, "a.pdf")
        XCTAssertEqual(r.messages[0].stableID, "m900")
    }

    // MARK: Runs & events (dashboard contract)

    func testRunStatusClassification() {
        for s in ["succeeded", "failed", "cancelled", "expired"] {
            let r = UARun(id: 1, conversation_id: 1, status: s, plan: nil, error: nil, cancel_requested: nil, usage: nil, step_count: nil, write_count: nil, created_at: nil, finished_at: nil, mine: nil)
            XCTAssertTrue(r.isTerminal, s); XCTAssertTrue(r.pollingShouldStop, s)
        }
        for s in ["waiting_input", "waiting_confirmation"] {
            let r = UARun(id: 1, conversation_id: 1, status: s, plan: nil, error: nil, cancel_requested: nil, usage: nil, step_count: nil, write_count: nil, created_at: nil, finished_at: nil, mine: nil)
            XCTAssertFalse(r.isTerminal, s); XCTAssertTrue(r.isParked, s); XCTAssertTrue(r.pollingShouldStop, s)
        }
        for s in ["queued", "running", "waiting_external"] {
            let r = UARun(id: 1, conversation_id: 1, status: s, plan: nil, error: nil, cancel_requested: nil, usage: nil, step_count: nil, write_count: nil, created_at: nil, finished_at: nil, mine: nil)
            XCTAssertFalse(r.pollingShouldStop, s)
        }
    }

    func testEventsPageWithMixedPayloads() throws {
        let json = """
        {"run":{"id":7,"conversation_id":1,"status":"running"},"events":[
          {"seq":1,"type":"plan_update","payload":{"plan":[{"text":"Look up the visit","status":"done"},"Summarize"]},"created_at":"x"},
          {"seq":2,"type":"tool_call","payload":{"tool":"visits.search"}},
          {"seq":3,"type":"model_turn","payload":{"text":"Working on it","tool_uses":[]}},
          {"seq":4,"type":"ask_user","payload":{"question":"Which one?","choices":["A","B"]}},
          {"seq":5,"type":"final","payload":{"text":"Done.","status":"succeeded","error":null,"plan":null}}
        ],"next_after":5,"has_more":false}
        """
        let r = try decode(UARunEventsResponse.self, json)
        XCTAssertEqual(r.events.count, 5)
        XCTAssertEqual(r.next_after, 5)
        XCTAssertEqual(r.events[0].payload?["plan"]?.arrayValue?.count, 2)
        XCTAssertEqual(r.events[0].payload?["plan"]?.arrayValue?[0]["status"]?.stringValue, "done")
        XCTAssertEqual(r.events[0].payload?["plan"]?.arrayValue?[1].stringValue, "Summarize")
        XCTAssertEqual(r.events[1].payload?["tool"]?.stringValue, "visits.search")
        XCTAssertEqual(r.events[3].payload?["choices"]?.arrayValue?.compactMap { $0.stringValue }, ["A", "B"])
        XCTAssertEqual(r.events[4].payload?["text"]?.stringValue, "Done.")
        XCTAssertNil(r.events[4].payload?["error"]?.stringValue)
    }

    // MARK: Proposals (server-gated confirmation)

    func testProposalViewAndNonceDecode() throws {
        let json = """
        {"proposal":{"proposal_id":31,"run_id":7,"action":"visits.update_times","label":"Change visit times","class":"W2",
          "preview":{"summary":"Move **visit 123** to 9:00–11:00","fields":[["Visit","#123"],["Date","2027-01-01"]],
                     "diff":[{"field":"start","from":"08:00","to":"09:00"}],"rows":[{"date":"2027-01-01","individual":"J. Doe","service":"HCBS","units":4,"visit":123}],
                     "sideEffects":["Claim will be re-queued"]},
          "escalated_because":["touches billed visit"],"status":"pending","button_only":false,"undo_until":null,"undo_of":null,"result":null},
         "confirm_nonce":"abc123"}
        """
        let r = try decode(UAProposalFetchResponse.self, json)
        XCTAssertEqual(r.confirm_nonce, "abc123")
        let p = r.proposal
        XCTAssertTrue(p.isPending)
        XCTAssertFalse(p.isRoutine)
        XCTAssertEqual(p.title, "Change visit times")
        XCTAssertEqual(p.preview?.fieldPairs.map { $0.0 }, ["Visit", "Date"])
        XCTAssertEqual(p.preview?.fieldPairs.map { $0.1 }, ["#123", "2027-01-01"])
        XCTAssertEqual(p.preview?.diff?.first?.to?.stringValue, "09:00")
        XCTAssertEqual(p.preview?.rows?.first?.units?.stringValue, "4")
        XCTAssertEqual(p.preview?.sideEffects, ["Claim will be re-queued"])
        XCTAssertEqual(p.escalated_because, ["touches billed visit"])
    }

    func testProposalActionResponseVariants() throws {
        let resumed = try decode(UAProposalActionResponse.self, #"{"proposal":{"proposal_id":31,"status":"executed","result":{"evidence":"Updated visit 123","link":"/visits/123"}},"run_resumed":true,"run_id":7}"#)
        XCTAssertEqual(resumed.run_resumed, true)
        XCTAssertEqual(resumed.proposal?.status, "executed")
        XCTAssertEqual(resumed.proposal?.result?.evidence, "Updated visit 123")
        let parked = try decode(UAProposalActionResponse.self, #"{"proposal":{"proposal_id":31,"status":"rejected"},"run_parked":true}"#)
        XCTAssertEqual(parked.run_parked, true)
        let undo = try decode(UAProposalActionResponse.self, #"{"proposal":{"proposal_id":31,"status":"undone"},"undo":{"proposal_id":32,"status":"executed","undo_of":31}}"#)
        XCTAssertEqual(undo.undo?.undo_of, 31)
    }

    func testErrorBodiesHumanize() throws {
        let stale = try decode(UAErrorBody.self, #"{"error":"stale_confirmation","message":"Confirmation expired"}"#)
        XCTAssertEqual(stale.error, "stale_confirmation")
        let active = try decode(UAErrorBody.self, #"{"error":"run_active","run_id":9,"status":"running"}"#)
        XCTAssertEqual(active.run_id, 9)
        let e = UnityWebSessionError.http(409, active, "")
        XCTAssertTrue(e.errorDescription!.contains("still working"))
        let forbidden = UnityWebSessionError.http(403, UAErrorBody(error: "forbidden", message: nil, run_id: nil, status: nil, retry_after: nil), "")
        XCTAssertTrue(forbidden.errorDescription!.contains("permission"))
        XCTAssertFalse(forbidden.isSessionProblem)
        XCTAssertTrue(UnityWebSessionError.notSignedIn.isSessionProblem)
    }

    // MARK: JSONValue

    func testJSONValueRoundTripAndDisplay() throws {
        let v = try decode(JSONValue.self, #"{"a":1,"b":"two","c":[true,null],"d":{"e":2.5}}"#)
        XCTAssertEqual(v["a"]?.stringValue, "1")
        XCTAssertEqual(v["b"]?.stringValue, "two")
        XCTAssertEqual(v["c"]?.arrayValue?.first?.boolValue, true)
        XCTAssertEqual(v["c"]?.displayText, "true, —")
        XCTAssertEqual(v["d"]?["e"]?.doubleValue, 2.5)
        let data = try JSONEncoder().encode(v)
        let back = try JSONDecoder().decode(JSONValue.self, from: data)
        XCTAssertEqual(back, v)
    }

    // MARK: Request bodies (what the server will receive)

    func testChatBodyMatchesDashboardShape() throws {
        let body = UnityAIClient.ChatBody(conversation_id: 12, message: "hello", page_context: .init(path: "/ios/unity-ai", client: "ios"))
        let obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as! [String: Any]
        XCTAssertEqual(obj["conversation_id"] as? Int, 12)
        XCTAssertEqual(obj["message"] as? String, "hello")
        XCTAssertEqual((obj["page_context"] as? [String: Any])?["path"] as? String, "/ios/unity-ai")
        XCTAssertNil(obj["api_key"]); XCTAssertNil(obj["model"]) // no client-side model/keys, ever
    }
}

// MARK: - Environment / config guards

final class UnityAIEnvironmentTests: XCTestCase {
    func testStagingTargetIsUnityAI() {
        // Build 135+: the Unity AI target talks to LIVE and shows no STAGING badges.
        XCTAssertFalse(AppEnvironment.isStaging)
        XCTAssertEqual(AppEnvironment.name, "live")
        XCTAssertEqual(AppEnvironment.brandName, "Unity AI")
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Unity AI")
        XCTAssertEqual(Bundle.main.bundleIdentifier, "net.fbhi.evvmobile.staging")
        XCTAssertEqual(AppEnvironment.apiHost, "d2hmfpgqkgeyu.cloudfront.net")
    }

    func testGoogleSignInIsConfiguredWithRealClient() {
        XCTAssertTrue(GoogleAuthConfig.isConfigured)
        XCTAssertTrue(GoogleAuthConfig.iosClientID.hasSuffix(".apps.googleusercontent.com"))
        XCTAssertFalse(GoogleAuthConfig.iosClientID.contains("REPLACE_ME"))
        XCTAssertTrue(GoogleAuthConfig.reversedClientID.hasPrefix("com.googleusercontent.apps."))
    }

    func testPortalBaseStripsApiSuffix() {
        XCTAssertEqual(APIClient.shared.portalBaseURL, "https://d2hmfpgqkgeyu.cloudfront.net")
        XCTAssertEqual(UnityWebSession.shared.portalURL.host, "d2hmfpgqkgeyu.cloudfront.net")
    }
}

// MARK: - Markdown

final class UnityMarkdownTests: XCTestCase {
    func testBlocksSplitCodeListsHeadings() {
        let md = """
        # Title
        Some **bold** text
        continues here.

        - one
        - two
        1. first
        2. second
        ```swift
        let x = 1
        ```
        > quoted
        ---
        """
        let b = UnityMarkdown.blocks(md)
        XCTAssertEqual(b.count, 7)
        if case .heading(let t, let l) = b[0] { XCTAssertEqual(t, "Title"); XCTAssertEqual(l, 1) } else { XCTFail() }
        if case .paragraph(let t) = b[1] { XCTAssertEqual(t, "Some **bold** text continues here.") } else { XCTFail() }
        if case .bullet(let l) = b[2] { XCTAssertEqual(l.map { $0.text }, ["one", "two"]) } else { XCTFail() }
        if case .numbered(let l) = b[3] { XCTAssertEqual(l.map { $0.text }, ["first", "second"]) } else { XCTFail() }
        if case .code(let c, let lang) = b[4] { XCTAssertEqual(c, "let x = 1"); XCTAssertEqual(lang, "swift") } else { XCTFail() }
        if case .quote(let q) = b[5] { XCTAssertEqual(q, "quoted") } else { XCTFail() }
        if case .rule = b[6] {} else { XCTFail() }
    }

    func testUnterminatedCodeBlockStillRenders() {
        let b = UnityMarkdown.blocks("```\nabc")
        if case .code(let c, _) = b[0] { XCTAssertEqual(c, "abc") } else { XCTFail() }
    }

    func testInlineMarkdownNeverThrows() {
        XCTAssertEqual(String(UnityMarkdown.inline("plain").characters), "plain")
        XCTAssertEqual(String(UnityMarkdown.inline("**b** and _i_").characters), "b and i")
        XCTAssertEqual(String(UnityMarkdown.inline("[unclosed **").characters), "[unclosed **")
    }
}

// MARK: - Store state machine (offline, deterministic)

@MainActor
final class UnityAIStoreTests: XCTestCase {
    func testFriendlyStatusAndErrors() {
        let s = UnityAIStore(client: UnityAIClient(), defaults: UserDefaults(suiteName: "unityai-tests")!, scope: "t")
        XCTAssertEqual(s.friendlyStatus("waiting_confirmation"), "Waiting for your confirmation")
        XCTAssertEqual(s.friendlyStatus("running"), "Thinking…")
        XCTAssertEqual(s.friendlyStatus("something_new"), "Something New")
        XCTAssertTrue(s.humanRunError("budget_exhausted").contains("steps"))
        XCTAssertEqual(s.humanTool("visits.search_by_date"), "visits › search by date")
        XCTAssertTrue(s.canSend)
    }

    func testRunParkedStillAllowsTyping() {
        let s = UnityAIStore(client: UnityAIClient(), defaults: UserDefaults(suiteName: "unityai-tests")!, scope: "t2")
        s.isBusy = true
        s.run = UARun(id: 1, conversation_id: 1, status: "waiting_confirmation", plan: nil, error: nil, cancel_requested: nil, usage: nil, step_count: nil, write_count: nil, created_at: nil, finished_at: nil, mine: true)
        XCTAssertTrue(s.canSend, "typing yes/no must stay possible while a proposal is pending")
        s.run = UARun(id: 1, conversation_id: 1, status: "running", plan: nil, error: nil, cancel_requested: nil, usage: nil, step_count: nil, write_count: nil, created_at: nil, finished_at: nil, mine: true)
        XCTAssertFalse(s.canSend)
    }
}

// MARK: - Build 139 — briefing (GET /ai/me/briefing, POST /ai/me/briefing/option) + schedules

extension UnityAIContractTests {

    func testBriefingEmpty() throws {
        let b = try decode(UABriefing.self, #"{"empty":true}"#)
        XCTAssertTrue(b.isEmpty)
        XCTAssertNil(b.conversationId)
    }

    func testBriefingFull() throws {
        let json = #"{"conversationId":501,"messageId":9001,"text":"Morning, Nick. 3 things today.","options":[{"id":"o1","label":"Draft replies"},{"id":2,"label":"Move my 2pm"}],"calendarStatus":"ok"}"#
        let b = try decode(UABriefing.self, json)
        XCTAssertFalse(b.isEmpty)
        XCTAssertEqual(b.conversationId, 501)
        XCTAssertEqual(b.messageId, 9001)
        XCTAssertEqual(b.options?.map { $0.id }, ["o1", "2"], "numeric option ids normalised to strings")
        XCTAssertEqual(b.options?.map { $0.label }, ["Draft replies", "Move my 2pm"])
        XCTAssertEqual(b.calendarStatus, "ok")
    }

    func testBriefingToleratesObjectCalendarStatusAndMissingOptions() throws {
        let b = try decode(UABriefing.self, #"{"conversationId":"12","messageId":3,"text":"Hi","calendarStatus":{"connected":false}}"#)
        XCTAssertEqual(b.conversationId, 12)
        XCTAssertNil(b.options)
        XCTAssertNil(b.calendarStatus)
    }

    func testBriefingOptionReturnsProposalCard() throws {
        let json = #"{"ok":true,"proposal":{"proposal_id":88,"run_id":41,"action":"email.send","label":"Send reply to Ellie","class":"W2","status":"pending","button_only":true,"preview":{"summary":"Reply to **Ellie**"}},"conversation_id":501}"#
        let r = try decode(UABriefingOptionResponse.self, json)
        XCTAssertEqual(r.allProposals.map { $0.proposal_id }, [88])
        XCTAssertEqual(r.allProposals.first?.isPending, true)
        XCTAssertEqual(r.allProposals.first?.run_id, 41)
    }

    func testSchedulesListShape() throws {
        // agent-schedules.js publicSchedule() — GET /ai/schedules
        let json = #"{"schedules":[{"id":3,"title":"Morning claims","prompt":"Summarize claims","cadence":{"kind":"weekdays","time":"08:00"},"cadence_text":"Weekdays at 8:00 AM","timezone":"America/New_York","status":"active","running":false,"next_run_at":1767358800000,"next_run_text":"Mon, Jan 4, 8:00 AM ET","last_run_at":null,"last_status":null,"last_summary":null,"last_error":null,"consecutive_failures":0,"created_at":1767300000000,"updated_at":1767300000000}],"limits":{"max":10,"kinds":["hourly","daily","weekdays","weekly","monthly"],"default_timezone":"America/New_York"}}"#
        let r = try decode(UASchedulesResponse.self, json)
        XCTAssertEqual(r.schedules.count, 1)
        XCTAssertEqual(r.schedules[0].cadenceKind, "weekdays")
        XCTAssertFalse(r.schedules[0].isOneTime)
        XCTAssertEqual(r.schedules[0].next_run_text, "Mon, Jan 4, 8:00 AM ET")
    }
}
