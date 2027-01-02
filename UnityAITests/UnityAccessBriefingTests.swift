import XCTest
@testable import EVVMobile

// Build 140 (2027-01-02) — Nick's build-139 feedback on the Unity briefing:
//   (1) missing Calendar access → plain "Please give me access …" + "Give access"
//       (grant_access), POST /ai/me/google-connect-token → web auth → ok=1 →
//       GET /ai/me/briefing?force=1; ok=0 → inline error. Never "connect".
//   (2) one bubble per briefing (dedupe by messageId, ignore the last shown id)
//   (3) open_task chip → Tasks tab with the run highlighted; unknown kinds ignored.

@MainActor
final class UnityAccessBriefingTests: XCTestCase {

    // MARK: stubs

    final class SeqBriefing: UnityBriefingTransport {
        var queue: [UABriefing]
        var forces: [Bool] = []
        var optionCalls: [String] = []
        init(_ q: [UABriefing]) { queue = q }
        func briefing(force: Bool) async throws -> UABriefing {
            forces.append(force)
            return queue.count > 1 ? queue.removeFirst() : (queue.first ?? UABriefing(empty: true))
        }
        func chooseBriefingOption(_ optionID: String) async throws -> UABriefingOptionResponse {
            optionCalls.append(optionID); throw UnityWebSessionError.http(404, nil, "no")
        }
    }

    final class StubAccess: UnityAccessTransport {
        var scopes: [String] = []
        var url = "https://d2hmfpgqkgeyu.cloudfront.net/auth/google?calendar=1&ct=abc"
        func googleAccessLink(scope: String) async throws -> UAGoogleAccessLink {
            scopes.append(scope); return UAGoogleAccessLink(token: "abc", url: url)
        }
    }

    final class StubAuth: UnityWebAuthenticating {
        var result: Result<URL, Error>
        var opened: [(URL, String)] = []
        init(_ r: Result<URL, Error>) { result = r }
        func authenticate(url: URL, callbackScheme: String) async throws -> URL {
            opened.append((url, callbackScheme)); return try result.get()
        }
    }

    static let scheme = "com.googleusercontent.apps.965407510424-s6m2p7oue9ta04ebljc4abgfgo363r4n"

    private func decode<T: Decodable>(_ t: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private func make(_ briefing: SeqBriefing, auth: StubAuth = StubAuth(.failure(UnityAccessError.cancelled)),
                      access: StubAccess = StubAccess(), defaults: UserDefaults? = nil)
        -> (UnityHomeModel, UnityAIStore, UnityLifecycleTests.FakeTransport) {
        let fake = UnityLifecycleTests.FakeTransport()
        fake.messagesByConv[173] = [UnityLifecycleTests.FakeTransport.message(458, "assistant", "Ellie replied.")]
        let d = defaults ?? UserDefaults(suiteName: "unity-access-\(UUID().uuidString)")!
        let store = UnityAIStore(client: fake, defaults: d, scope: "t", briefing: briefing)
        let home = UnityHomeModel(store: store, briefingClient: briefing, now: Date.init,
                                  accessClient: access, authenticator: auth, callbackScheme: Self.scheme)
        return (home, store, fake)
    }

    private func options(_ store: UnityAIStore) -> [UABriefingOption] {
        store.items.flatMap { item -> [UABriefingOption] in if case .options(_, let o) = item { return o }; return [] }
    }

    private func assistantTexts(_ store: UnityAIStore) -> [String] {
        store.items.compactMap { item -> String? in if case .message(_, "assistant", let t) = item { return t }; return nil }
    }

    private let needsAccessJSON = #"{"conversationId":173,"messageId":458,"text":"Ellie replied.\n\nPlease give me access to your Google Calendar so I can find times that work.","options":[{"kind":"grant_access","scope":"calendar","label":"Give access","url":"https://x/auth/google?calendar=1&ct=t"},{"kind":"open_task","label":"Open task","runId":88,"conversationId":12,"title":"Schedule the SSB EHR meeting"},{"kind":"mystery","label":"??"}],"calendarStatus":"needs_access"}"#

    private let slotsJSON = #"{"conversationId":173,"messageId":461,"text":"Ellie replied. These times work:","options":[{"kind":"slot","id":"s1","label":"Mon 10:00"},{"id":"s2","label":"Tue 2:00"},{"id":"no","label":"Not now"}],"calendarStatus":"ok"}"#

    // MARK: decode

    func testDecodeGrantAccessAndOpenTaskOptions() throws {
        let b = try decode(UABriefing.self, needsAccessJSON)
        XCTAssertEqual(b.normalizedCalendarStatus, "needs_access")
        XCTAssertTrue(b.needsCalendarAccess)
        let opts = b.options ?? []
        XCTAssertEqual(opts.count, 3)
        XCTAssertEqual(opts[0].optionKind, .grantAccess)
        XCTAssertEqual(opts[0].scope, "calendar")
        XCTAssertEqual(opts[0].displayLabel, "Give access")
        XCTAssertEqual(opts[0].url, "https://x/auth/google?calendar=1&ct=t")
        XCTAssertFalse(opts[0].id.isEmpty, "typed options get a stable id")
        XCTAssertEqual(opts[1].optionKind, .openTask)
        XCTAssertEqual(opts[1].runId, 88)
        XCTAssertEqual(opts[1].conversationId, 12)
        XCTAssertEqual(opts[1].title, "Schedule the SSB EHR meeting")
        XCTAssertEqual(opts[2].optionKind, .unknown)
        XCTAssertEqual(b.displayOptions.map { $0.optionKind }, [.grantAccess, .openTask], "unknown kinds ignored")
        XCTAssertEqual(b.displayText, b.text, "v0.4.907 wording kept as-is")

        // string ids for runId/conversationId, slots without kind
        let o = try decode(UABriefingOption.self, #"{"kind":"open_task","runId":"9","conversationId":"4"}"#)
        XCTAssertEqual(o.runId, 9); XCTAssertEqual(o.conversationId, 4); XCTAssertEqual(o.displayLabel, "Open task")
        XCTAssertEqual(try decode(UABriefingOption.self, #"{"id":3,"label":"Mon"}"#).optionKind, .slot)
    }

    func testLegacyNeedsConnectMapsToNeedsAccessWithGiveAccessAndNoConnectWording() throws {
        let legacy = try decode(UABriefing.self, #"{"conversationId":173,"messageId":458,"text":"Ellie replied and can't do Thursday, Jan 7. Connect Google Calendar in Settings → Unity to let me suggest times.\n1 task has a question for you.","calendarStatus":"needs_connect"}"#)
        XCTAssertEqual(legacy.normalizedCalendarStatus, "needs_access")
        XCTAssertTrue(legacy.needsCalendarAccess)
        let t = legacy.displayText
        XCTAssertTrue(t.contains(UABriefing.calendarAccessSentence), t)
        XCTAssertTrue(t.hasPrefix("Ellie replied and can't do Thursday, Jan 7. Please give me access"), t)
        XCTAssertTrue(t.contains("1 task has a question for you."))
        XCTAssertNil(t.range(of: "connect", options: .caseInsensitive), "no connect wording: \(t)")
        XCTAssertNil(t.range(of: "Settings → Unity"))
        XCTAssertEqual(legacy.displayOptions.map { $0.optionKind }, [.grantAccess], "a Give access button is synthesized")
        XCTAssertEqual(legacy.displayOptions.first?.displayLabel, "Give access")

        let ok = try decode(UABriefing.self, slotsJSON)
        XCTAssertFalse(ok.needsCalendarAccess)
        XCTAssertEqual(ok.displayOptions.count, 3, "no Give access when Calendar is fine")
        XCTAssertFalse(UABriefing(calendarStatus: "ok").needsCalendarAccess)
        XCTAssertEqual(UABriefing(calendarStatus: "granted").normalizedCalendarStatus, "ok")
        // Non-calendar "Settings → Unity" notes are not rewritten.
        let other = "Turn on reply alerts in Settings → Unity."
        XCTAssertEqual(UABriefing.rewriteLegacyAccessWording(other), other)
    }

    func testRelaunchOnSameConversationRestoresButtonsWithoutNewBubble() async throws {
        let d = UserDefaults(suiteName: "unity-access-restore-\(UUID().uuidString)")!
        let legacy = try decode(UABriefing.self, #"{"conversationId":173,"messageId":458,"text":"Ellie replied.","calendarStatus":"needs_connect"}"#)
        let (home1, _, _) = make(SeqBriefing([legacy]), defaults: d)
        await home1.checkBriefing(reason: "sign-in")
        let (home2, store2, _) = make(SeqBriefing([legacy]), defaults: d)
        await store2.openConversation(id: 173)   // boot reopened the last conversation
        store2.items = store2.items.filter { if case .options = $0 { return false }; return true }
        await home2.checkBriefing(reason: "sign-in")
        XCTAssertEqual(home2.briefingPresentations, 0)
        XCTAssertEqual(assistantTexts(store2).count, 1, "no second bubble")
        XCTAssertEqual(options(store2).map { $0.optionKind }, [.grantAccess], "Give access restored in place")
    }

    func testHistoryLoadRewritesLegacyCalendarWording() async {
        let fake = UnityLifecycleTests.FakeTransport()
        fake.messagesByConv[5] = [UnityLifecycleTests.FakeTransport.message(1, "assistant", "Ellie replied. Connect Google Calendar in Settings → Unity to let me suggest times.")]
        let store = UnityAIStore(client: fake, defaults: UserDefaults(suiteName: "unity-hist-\(UUID().uuidString)")!, scope: "t", briefing: SeqBriefing([]))
        await store.openConversation(id: 5)
        XCTAssertEqual(assistantTexts(store), ["Ellie replied. " + UABriefing.calendarAccessSentence])
    }

    func testPrefsCalendarAccessStatus() throws {
        let base = #"{"completion_push":true,"inbox_watch":false,"inbox_interval_min":15,"followup_watch":false,"followup_hours":48,"style_learning":false"#
        XCTAssertTrue(try decode(UAPrefs.self, base + #","google_calendar":"connected"}"#).calendarAccessGranted)
        XCTAssertTrue(try decode(UAPrefs.self, base + #","google_calendar":"granted"}"#).calendarAccessGranted)
        XCTAssertFalse(try decode(UAPrefs.self, base + #","google_calendar":"reconnect"}"#).calendarAccessGranted)
        XCTAssertFalse(try decode(UAPrefs.self, base + #","google_calendar":"needs_access"}"#).calendarAccessGranted)
        XCTAssertFalse(try decode(UAPrefs.self, base + "}").calendarAccessGranted, "older server: no field → Give access")
        // v0.4.907 google_calendar_access wins when present
        XCTAssertTrue(try decode(UAPrefs.self, base + #","google_calendar":"reconnect","google_calendar_access":"granted"}"#).calendarAccessGranted)
        XCTAssertFalse(try decode(UAPrefs.self, base + #","google_calendar":"connected","google_calendar_access":"needs_access"}"#).calendarAccessGranted)
    }

    // MARK: (2) one bubble per briefing

    func testOneBubblePerBriefingDedupeByMessageId() async throws {
        let b = try decode(UABriefing.self, needsAccessJSON)
        let stub = SeqBriefing([b])
        let (home, store, _) = make(stub)
        await home.checkBriefing(reason: "sign-in")
        XCTAssertEqual(assistantTexts(store).count, 1, "history row m458 updated in place, not appended")
        XCTAssertEqual(store.items.filter { $0.id == "m458" }.count, 1)
        XCTAssertEqual(options(store).map { $0.optionKind }, [.grantAccess, .openTask])

        // Same messageId shown again directly → still one bubble, one options row.
        store.showBriefing(b)
        store.showBriefing(b)
        XCTAssertEqual(assistantTexts(store).count, 1)
        XCTAssertEqual(store.items.filter { if case .options = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(store.lastShownBriefingMessageID, 458)
    }

    func testResponseWithLastShownMessageIdIsIgnoredAcrossRelaunch() async throws {
        let d = UserDefaults(suiteName: "unity-access-relaunch-\(UUID().uuidString)")!
        let b = try decode(UABriefing.self, needsAccessJSON)
        let (home1, _, _) = make(SeqBriefing([b]), defaults: d)
        await home1.checkBriefing(reason: "sign-in")
        XCTAssertEqual(home1.briefingPresentations, 1)

        // "Relaunch": new home + store on the same defaults; server returns the same message.
        let (home2, store2, _) = make(SeqBriefing([b]), defaults: d)
        home2.selection = .tasks
        await home2.checkBriefing(reason: "sign-in")
        XCTAssertEqual(home2.briefingPresentations, 0, "last shown id → ignored")
        XCTAssertEqual(home2.selection, .tasks, "user not yanked to the same briefing")
        XCTAssertTrue(store2.items.isEmpty)
    }

    func testNewBriefingReplacesOldButtonsWithoutDuplicatingBubbles() async throws {
        let (_, store, _) = make(SeqBriefing([]))
        store.showBriefing(try decode(UABriefing.self, needsAccessJSON))
        store.showBriefing(try decode(UABriefing.self, slotsJSON))
        XCTAssertEqual(store.items.filter { if case .options = $0 { return true }; return false }.count, 1, "one live set of buttons")
        XCTAssertEqual(options(store).map { $0.label }, ["Mon 10:00", "Tue 2:00", "Not now"])
        XCTAssertEqual(assistantTexts(store).count, 2, "two different briefings = two messages, each once")
    }

    // MARK: (1) Give access → force=1

    func testGiveAccessOkRerunsBriefingWithForceAndShowsSlots() async throws {
        let stub = SeqBriefing([try decode(UABriefing.self, needsAccessJSON), try decode(UABriefing.self, slotsJSON)])
        let auth = StubAuth(.success(URL(string: Self.scheme + ":/google-connected?ok=1")!))
        let access = StubAccess()
        let (home, store, _) = make(stub, auth: auth, access: access)
        await home.checkBriefing(reason: "sign-in")
        XCTAssertEqual(home.calendarAccessGranted, false)
        guard let grant = options(store).first(where: { $0.optionKind == .grantAccess }),
              let itemID = store.items.first(where: { if case .options = $0 { return true }; return false })?.id else {
            return XCTFail("Give access button missing")
        }
        home.selection = .chats
        await store.chooseBriefingOption(grant, itemID: itemID)

        XCTAssertEqual(access.scopes, ["calendar"], "POST /ai/me/google-connect-token once")
        XCTAssertEqual(auth.opened.count, 1)
        XCTAssertEqual(auth.opened.first?.0.absoluteString, access.url, "opens the server-minted url")
        XCTAssertEqual(auth.opened.first?.1, Self.scheme, "callback scheme = reversed client id")
        XCTAssertTrue(stub.optionCalls.isEmpty, "grant_access never POSTs /briefing/option")
        XCTAssertEqual(stub.forces, [false, true], "re-run with force=1 after access granted")
        XCTAssertEqual(home.forcedBriefingRequests, 1)
        XCTAssertEqual(home.calendarAccessGranted, true)
        XCTAssertEqual(home.selection, .unity, "slots shown in the Unity tab")
        XCTAssertEqual(options(store).map { $0.label }, ["Mon 10:00", "Tue 2:00", "Not now"])
        XCTAssertFalse(options(store).contains { $0.optionKind == .grantAccess }, "Give access gone")
        XCTAssertFalse(store.items.contains { $0.id == "access-note" })
    }

    func testForcedRefreshBypassesDebounceAndEmptyResultStillDropsGiveAccess() async throws {
        let stub = SeqBriefing([try decode(UABriefing.self, needsAccessJSON), UABriefing(empty: true)])
        let auth = StubAuth(.success(URL(string: Self.scheme + ":/google-connected?ok=1")!))
        let (home, store, _) = make(stub, auth: auth)
        await home.checkBriefing(reason: "sign-in")
        let ok = await home.grantAccess(scope: "calendar", fromSettings: true)
        XCTAssertTrue(ok)
        XCTAssertEqual(stub.forces, [false, true], "force request made inside the 10-min window")
        XCTAssertFalse(options(store).contains { $0.optionKind == .grantAccess })
        XCTAssertFalse(home.showSettings)
    }

    func testGiveAccessOkZeroShowsInlineErrorAndKeepsButton() async throws {
        let stub = SeqBriefing([try decode(UABriefing.self, needsAccessJSON)])
        let auth = StubAuth(.success(URL(string: Self.scheme + ":/google-connected?ok=0&error=account_mismatch")!))
        let (home, store, _) = make(stub, auth: auth)
        await home.checkBriefing(reason: "sign-in")
        await home.grantAccess(options(store).first { $0.optionKind == .grantAccess }!)
        XCTAssertEqual(stub.forces, [false], "no force refresh on ok=0")
        guard case .note(_, let kind, let text)? = store.items.first(where: { $0.id == "access-note" }) else {
            return XCTFail("inline error missing")
        }
        XCTAssertEqual(kind, "warning")
        XCTAssertTrue(text.contains("doesn't match"), text)
        XCTAssertNil(text.range(of: "connect", options: .caseInsensitive))
        XCTAssertTrue(options(store).contains { $0.optionKind == .grantAccess }, "button stays for another try")
        XCTAssertNotEqual(home.calendarAccessGranted, true)
    }

    func testGiveAccessCancelledIsSilent() async throws {
        let stub = SeqBriefing([try decode(UABriefing.self, needsAccessJSON)])
        let (home, store, _) = make(stub, auth: StubAuth(.failure(UnityAccessError.cancelled)))
        await home.checkBriefing(reason: "sign-in")
        let ok = await home.grantAccess(scope: "calendar", fromSettings: false)
        XCTAssertFalse(ok)
        XCTAssertFalse(store.items.contains { $0.id == "access-note" })
        XCTAssertNil(home.lastAccessError)
        XCTAssertFalse(home.grantingAccess)
    }

    func testCallbackParsing() {
        XCTAssertEqual(UnityAccessCallback(url: URL(string: Self.scheme + ":/google-connected?ok=1")!), UnityAccessCallback(ok: true, error: nil))
        let bad = UnityAccessCallback(url: URL(string: Self.scheme + ":/google-connected?ok=0&error=account_mismatch")!)
        XCTAssertEqual(bad?.ok, false); XCTAssertEqual(bad?.error, "account_mismatch")
        for e in ["account_mismatch", "access_denied", "expired", "other"] {
            let m = UnityAccessCallback(ok: false, error: e).message
            XCTAssertNil(m.range(of: "connect", options: .caseInsensitive), m)
            XCTAssertTrue(m.contains("Give access"), m)
        }
    }

    // MARK: (3) open_task

    func testOpenTaskSwitchesToTasksAndHighlightsRun() async throws {
        let stub = SeqBriefing([try decode(UABriefing.self, needsAccessJSON)])
        let (home, store, _) = make(stub)
        let tasksStub = UnityTabsBriefingTasksTests.StubTasks()
        let tasks = UnityTasksViewModel(client: tasksStub)
        home.tasks = tasks
        await home.checkBriefing(reason: "sign-in")
        guard let open = options(store).first(where: { $0.optionKind == .openTask }) else { return XCTFail("open_task chip missing") }
        await store.chooseBriefingOption(open, itemID: "bo458")
        XCTAssertEqual(home.selection, .tasks)
        XCTAssertEqual(tasks.highlightedRowID, "r88")
        XCTAssertEqual(tasks.waitingRows.first?.title, "Schedule the SSB EHR meeting")
        XCTAssertEqual(tasks.waitingRows.first?.conversationID, 12)
        XCTAssertTrue(stub.optionCalls.isEmpty, "open_task never POSTs /briefing/option")

        var opened: Int?
        tasks.onOpenConversation = { opened = $0 }
        await tasks.perform(.open, on: tasks.waitingRows[0])
        XCTAssertEqual(opened, 12)

        // Unknown kinds do nothing.
        home.selection = .chats
        await store.chooseBriefingOption(UABriefingOption(id: "x", label: "?", kind: "mystery"), itemID: "bo458")
        XCTAssertEqual(home.selection, .chats)
        XCTAssertTrue(stub.optionCalls.isEmpty)
    }

    func testWaitingRunTitleDerivation() {
        func run(_ plan: JSONValue?, conv: Int? = 3) -> UARun {
            UARun(id: 5, conversation_id: conv, status: "waiting_input", plan: plan, error: nil, cancel_requested: nil,
                  usage: nil, step_count: nil, write_count: nil, created_at: nil, finished_at: nil, mine: true)
        }
        XCTAssertEqual(UnityTasksViewModel.row(forRun: run(.object(["title": .string("A"), "goal": .string("B")]))).title, "A")
        XCTAssertEqual(UnityTasksViewModel.row(forRun: run(.object(["goal": .string("B")]))).title, "B")
        XCTAssertEqual(UnityTasksViewModel.row(forRun: run(.object(["steps": .array([.object(["text": .string("Step one")])])]))).title, "Step one")
        XCTAssertEqual(UnityTasksViewModel.row(forRun: run(nil)).title, "Task #5")
        XCTAssertEqual(UnityTasksViewModel.row(forRun: run(nil)).actions, [.open])
        XCTAssertEqual(UnityTasksViewModel.row(forRun: run(nil, conv: nil)).actions, [])
    }
}
