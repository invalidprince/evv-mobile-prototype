import XCTest
@testable import EVVMobile

// Build 138 — app lifecycle / transport-loss regression (live run 21, 2027-01-01
// 16:00): POST /ai/chat was accepted and the run reached waiting_input on the
// server, but the phone had gone to another app, the socket died, and the
// client showed "You appear to be offline" with the message bubble removed.
//
// The store must: never treat iOS suspension as an outage, never cancel the
// server's run, reconcile a failed send against GET /ai/runs before calling it
// a failure (no duplicate submission), pause polling in the background and
// resume the SAME run in the foreground, and still fail honestly when the
// message truly never arrived.

@MainActor
final class UnityLifecycleTests: XCTestCase {

    // MARK: fake transport

    class FakeTransport: UnityAITransport { // non-final: UnityLostChatTests subclasses it
        var runsOnServer: [UARun] = []
        var messagesByConv: [Int: [UAMessage]] = [:]
        var eventsByRun: [Int: [UARunEvent]] = [:]
        var sendBehaviour: (() throws -> (Int, UAChatResponse))?
        var runsReachable = true
        var sendCount = 0
        var runsCalls = 0
        var eventsCalls = 0
        var cancelCalls = 0
        var eventsError: Error?

        static func decode<T: Decodable>(_ t: T.Type, _ json: String) -> T {
            try! JSONDecoder().decode(t, from: Data(json.utf8))
        }
        static func run(_ id: Int, conv: Int, status: String, createdAt: String? = nil) -> UARun {
            decode(UARun.self, "{\"id\":\(id),\"conversation_id\":\(conv),\"status\":\"\(status)\",\"created_at\":\(createdAt.map { "\"\($0)\"" } ?? "null"),\"mine\":true}")
        }
        static func message(_ id: Int, _ role: String, _ text: String) -> UAMessage {
            decode(UAMessage.self, "{\"id\":\(id),\"role\":\"\(role)\",\"content\":\"\(text)\"}")
        }
        static func event(_ seq: Int, _ type: String, _ payload: String) -> UARunEvent {
            decode(UARunEvent.self, "{\"seq\":\(seq),\"type\":\"\(type)\",\"payload\":\(payload)}")
        }

        func listConversations() async throws -> [UAConversation] { [] }
        func createConversation() async throws -> UAConversation { FakeTransport.decode(UAConversation.self, "{\"id\":99}") }
        func messages(conversationID: Int) async throws -> UAMessagesResponse {
            let ms = messagesByConv[conversationID] ?? []
            let body = "{\"conversation\":{\"id\":\(conversationID),\"title\":\"Conv \(conversationID)\"},\"messages\":[" + ms.map { "{\"id\":\($0.id ?? 0),\"role\":\"\($0.role)\",\"content\":\"\($0.content)\"}" }.joined(separator: ",") + "]}"
            return FakeTransport.decode(UAMessagesResponse.self, body)
        }
        func deleteConversation(_ id: Int) async throws {}
        func sendChat(conversationID: Int?, message: String) async throws -> (status: Int, body: UAChatResponse) {
            sendCount += 1
            guard let b = sendBehaviour else { throw UnityWebSessionError.offline(URLError(.networkConnectionLost)) }
            let (s, body) = try b()
            return (s, body)
        }
        func run(_ id: Int) async throws -> UARun {
            guard let r = runsOnServer.first(where: { $0.id == id }) else { throw UnityWebSessionError.http(404, nil, "no") }
            return r
        }
        func runs() async throws -> [UARun] {
            runsCalls += 1
            if !runsReachable { throw UnityWebSessionError.offline(URLError(.notConnectedToInternet)) }
            return runsOnServer
        }
        func events(runID: Int, after: Int, limit: Int) async throws -> UARunEventsResponse {
            eventsCalls += 1
            if let e = eventsError { throw e }
            let evs = (eventsByRun[runID] ?? []).filter { $0.seq > after }
            let r = runsOnServer.first { $0.id == runID }
            let runJSON = r.map { "{\"id\":\($0.id),\"conversation_id\":\($0.conversation_id ?? 0),\"status\":\"\($0.status)\",\"mine\":true}" } ?? "null"
            let body = "{\"run\":\(runJSON),\"events\":[" + evs.map { "{\"seq\":\($0.seq),\"type\":\"\($0.type)\",\"payload\":\($0.payload.map { String(data: try! JSONEncoder().encode($0), encoding: .utf8)! } ?? "null")}" }.joined(separator: ",") + "],\"next_after\":\(evs.last?.seq ?? after)}"
            return FakeTransport.decode(UARunEventsResponse.self, body)
        }
        func cancel(runID: Int) async throws -> UACancelResponse { cancelCalls += 1; return FakeTransport.decode(UACancelResponse.self, "{\"ok\":true}") }
        func proposals(runID: Int) async throws -> UAProposalsForRunResponse { FakeTransport.decode(UAProposalsForRunResponse.self, "{\"proposals\":[]}") }
        func fetchProposal(_ id: Int) async throws -> UAProposalFetchResponse { throw UnityWebSessionError.http(404, nil, "no") }
        func confirm(proposalID: Int, nonce: String) async throws -> UAProposalActionResponse { throw UnityWebSessionError.http(404, nil, "no") }
        func reject(proposalID: Int) async throws -> UAProposalActionResponse { throw UnityWebSessionError.http(404, nil, "no") }
        func undo(proposalID: Int) async throws -> UAProposalActionResponse { throw UnityWebSessionError.http(404, nil, "no") }
        func prefs() async throws -> UAPrefs { throw UnityWebSessionError.http(404, nil, "no") }
        func updatePrefs(_ patch: UnityAIClient.PrefsPatch) async throws -> UAPrefs { throw UnityWebSessionError.http(404, nil, "no") }
        func refreshStyle() async throws -> UAPrefs { throw UnityWebSessionError.http(404, nil, "no") }
        func sendTestPush() async throws -> UAPushTestResponse { FakeTransport.decode(UAPushTestResponse.self, "{}") }
        func followups() async throws -> [UAFollowup] { [] }
        func cancelFollowup(_ id: Int) async throws {}
    }

    private func makeStore(_ t: FakeTransport) -> UnityAIStore {
        let d = UserDefaults(suiteName: "unity-lifecycle-tests-\(UUID().uuidString)")!
        return UnityAIStore(client: t, defaults: d, scope: "t")
    }
    private func userBubbles(_ s: UnityAIStore) -> [String] {
        s.items.compactMap { if case .message(_, let role, let t) = $0, role == "user" { return t }; return nil }
    }
    private func errorItems(_ s: UnityAIStore) -> Int { s.items.filter { if case .error = $0 { return true }; return false }.count }
    private func wait(_ cond: @escaping () -> Bool, timeout: TimeInterval = 3) async {
        let end = Date().addingTimeInterval(timeout)
        while !cond() && Date() < end { try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    // MARK: 1. The run-21 scenario

    func testSocketDiesButServerAcceptedTheRun_adoptsRunInsteadOfOffline() async {
        let t = FakeTransport()
        let s = makeStore(t)
        // The server accepted the message (run 21 → waiting_input) even though our socket died.
        t.runsOnServer = [FakeTransport.run(21, conv: 7, status: "waiting_input", createdAt: ISO8601DateFormatter().string(from: Date()))]
        t.messagesByConv[7] = [FakeTransport.message(1, "user", "Follow-up with Ellie about scheduling our meeting"),
                               FakeTransport.message(2, "assistant", "Do you know Ellie's last name or email address?")]
        t.eventsByRun[21] = [FakeTransport.event(1, "ask_user", "{\"question\":\"Do you know Ellie's last name or email address?\"}")]
        t.sendBehaviour = nil // sendChat throws .offline

        await s.send("Follow-up with Ellie about scheduling our meeting")

        XCTAssertEqual(t.sendCount, 1, "exactly one submission")
        XCTAssertFalse(s.isOffline, "iOS suspension / dropped socket is not an outage")
        XCTAssertNil(s.banner)
        XCTAssertEqual(errorItems(s), 0, "no inline error")
        XCTAssertEqual(userBubbles(s), ["Follow-up with Ellie about scheduling our meeting"], "bubble kept (from the server's persisted copy)")
        XCTAssertEqual(s.conversation?.id, 7, "adopted the server's conversation")
        XCTAssertEqual(s.run?.id, 21, "attached to the SAME run")
        XCTAssertEqual(t.cancelCalls, 0, "never cancels the server's run")
        await wait { !s.isBusy || s.run?.status == "waiting_input" }
        XCTAssertEqual(s.run?.status, "waiting_input")
    }

    func testRetryAfterFailedSendAttachesInsteadOfDuplicating() async {
        let t = FakeTransport()
        let s = makeStore(t)
        t.runsReachable = false           // first: really unreachable → honest error with Retry
        await s.send("hello unity")
        XCTAssertTrue(s.isOffline)
        XCTAssertEqual(errorItems(s), 1)
        XCTAssertEqual(userBubbles(s), [], "optimistic bubble removed on honest failure")
        // Network back; the earlier POST had in fact landed server-side.
        t.runsReachable = true
        t.runsOnServer = [FakeTransport.run(30, conv: 3, status: "succeeded")]
        t.messagesByConv[3] = [FakeTransport.message(1, "user", "hello unity"), FakeTransport.message(2, "assistant", "Hi!")]
        t.eventsByRun[30] = [FakeTransport.event(1, "final", "{\"text\":\"Hi!\"}")]
        await s.retryLast()
        XCTAssertEqual(t.sendCount, 1, "Retry reconciled instead of re-sending — no duplicate")
        XCTAssertEqual(s.run?.id, 30)
        XCTAssertFalse(s.isOffline); XCTAssertEqual(errorItems(s), 0)
        XCTAssertEqual(userBubbles(s), ["hello unity"])
    }

    func testTrulyLostMessageStillFailsHonestly() async {
        let t = FakeTransport()
        let s = makeStore(t)
        t.runsOnServer = []                // reachable, but nothing was accepted
        await s.send("never arrived")
        XCTAssertEqual(t.runsCalls, 1, "checked the server before failing")
        XCTAssertEqual(errorItems(s), 1, "honest failure + Retry")
        XCTAssertEqual(userBubbles(s), [])
        XCTAssertFalse(s.isBusy)
    }

    // MARK: 2. Background / foreground

    func testBackgroundPausesPollingWithoutOfflineAndForegroundResumesSameRun() async {
        let t = FakeTransport()
        let s = makeStore(t)
        t.runsOnServer = [FakeTransport.run(40, conv: 5, status: "running")]
        t.sendBehaviour = { (202, FakeTransport.decode(UAChatResponse.self, "{\"conversation_id\":5,\"run_id\":40,\"status\":\"queued\",\"agent\":true}")) }
        await s.send("long task")
        XCTAssertEqual(s.run?.id, 40); XCTAssertNotNil(s.pollTask)
        await wait { t.eventsCalls >= 1 }

        // Phone goes to another app. Polling stops; nothing else changes.
        s.scenePhaseChanged(active: false)
        XCTAssertNil(s.pollTask, "polling paused")
        XCTAssertEqual(s.pausedRunID, 40)
        XCTAssertEqual(s.run?.id, 40, "run kept")
        XCTAssertFalse(s.isOffline); XCTAssertNil(s.banner); XCTAssertEqual(errorItems(s), 0)
        XCTAssertEqual(t.cancelCalls, 0, "background never cancels")
        XCTAssertTrue(s.isBusy, "still shown as in progress")
        let callsWhileBackgrounded = t.eventsCalls
        try? await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(t.eventsCalls, callsWhileBackgrounded, "no polling in the background")

        // Meanwhile the server finished.
        t.runsOnServer = [FakeTransport.run(40, conv: 5, status: "succeeded")]
        t.eventsByRun[40] = [FakeTransport.event(1, "final", "{\"text\":\"All done while you were away.\"}")]
        // finishRun re-reads the persisted transcript from the server (source of truth).
        t.messagesByConv[5] = [FakeTransport.message(1, "user", "long task"), FakeTransport.message(2, "assistant", "All done while you were away.")]

        s.scenePhaseChanged(active: true)
        await wait { s.run?.status == "succeeded" && !s.isBusy }
        XCTAssertEqual(s.run?.id, 40, "resumed the SAME run")
        XCTAssertEqual(s.run?.status, "succeeded")
        XCTAssertEqual(t.sendCount, 1, "no re-submission on foreground")
        XCTAssertFalse(s.isOffline); XCTAssertEqual(errorItems(s), 0)
        XCTAssertTrue(s.items.contains { if case .message(_, let role, let text) = $0 { return role == "assistant" && text.contains("All done") }; return false }, "final answer restored")
    }

    func testPollErrorWhileInactiveIsNotOffline() async {
        let t = FakeTransport()
        let s = makeStore(t)
        t.runsOnServer = [FakeTransport.run(41, conv: 6, status: "running")]
        t.sendBehaviour = { (202, FakeTransport.decode(UAChatResponse.self, "{\"conversation_id\":6,\"run_id\":41,\"status\":\"queued\",\"agent\":true}")) }
        t.eventsError = UnityWebSessionError.offline(URLError(.networkConnectionLost))
        s.scenePhaseChanged(active: false)   // simulate: suspension happened before the socket error surfaced
        await s.send("x")
        await wait { s.pollTask == nil }
        XCTAssertFalse(s.isOffline, "poll failure while inactive is parked, not an outage")
        XCTAssertNil(s.banner)
        XCTAssertEqual(s.pausedRunID, 41)
    }

    func testSendFailsWhileInactive_settlesOnForeground() async {
        let t = FakeTransport()
        let s = makeStore(t)
        t.runsReachable = false
        s.scenePhaseChanged(active: false)
        await s.send("sent while switching apps")
        XCTAssertNotNil(s.pendingSend, "deferred, not failed")
        XCTAssertFalse(s.isOffline); XCTAssertEqual(errorItems(s), 0)
        XCTAssertEqual(userBubbles(s), ["sent while switching apps"], "bubble kept while pending")
        XCTAssertEqual(s.statusText, "Waiting to reconnect…")
        // Foreground: the server has it after all.
        t.runsReachable = true
        t.runsOnServer = [FakeTransport.run(50, conv: 9, status: "waiting_confirmation")]
        t.messagesByConv[9] = [FakeTransport.message(1, "user", "sent while switching apps")]
        s.scenePhaseChanged(active: true)
        await wait { s.run?.id == 50 }
        XCTAssertNil(s.pendingSend)
        XCTAssertEqual(s.run?.id, 50); XCTAssertEqual(t.sendCount, 1)
        XCTAssertEqual(errorItems(s), 0); XCTAssertFalse(s.isOffline)
    }

    func testSendFailsWhileInactive_foregroundFindsNothing_thenHonestRetry() async {
        let t = FakeTransport()
        let s = makeStore(t)
        t.runsReachable = false
        s.scenePhaseChanged(active: false)
        await s.send("lost for real")
        XCTAssertNotNil(s.pendingSend)
        t.runsReachable = true; t.runsOnServer = []
        s.scenePhaseChanged(active: true)
        await wait { s.pendingSend == nil && !s.isBusy }
        XCTAssertEqual(errorItems(s), 1, "honest failure once we KNOW it never arrived")
        XCTAssertEqual(userBubbles(s), [])
        XCTAssertEqual(t.sendCount, 1)
    }

    func testIsRecentParsesBothIsoShapes() {
        let now = Date()
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        XCTAssertTrue(UnityAIStore.isRecent(f.string(from: now.addingTimeInterval(-60)), within: 900, now: now))
        XCTAssertFalse(UnityAIStore.isRecent(f.string(from: now.addingTimeInterval(-3600)), within: 900, now: now))
        let g = ISO8601DateFormatter()
        XCTAssertTrue(UnityAIStore.isRecent(g.string(from: now.addingTimeInterval(-10)), within: 900, now: now))
        XCTAssertTrue(UnityAIStore.isRecent(nil, within: 900, now: now), "unknown time → the message-text check decides")
    }
}
