import XCTest
@testable import EVVMobile

// Build 139 (2027-01-02) — Unity tab container, briefing-on-open coordinator,
// and the Tasks list mapping. Network is stubbed; the store runs against the
// same FakeTransport the build-138 lifecycle tests use.

@MainActor
final class UnityTabsBriefingTasksTests: XCTestCase {

    // MARK: stubs

    final class StubBriefing: UnityBriefingTransport {
        var result: Result<UABriefing, Error>
        var optionResponse: UABriefingOptionResponse?
        var calls = 0
        var optionCalls: [String] = []
        init(_ r: Result<UABriefing, Error>) { result = r }
        var forces: [Bool] = []
        func briefing(force: Bool) async throws -> UABriefing { calls += 1; forces.append(force); return try result.get() }
        func chooseBriefingOption(_ optionID: String) async throws -> UABriefingOptionResponse {
            optionCalls.append(optionID)
            guard let r = optionResponse else { throw UnityWebSessionError.http(404, nil, "no") }
            return r
        }
    }

    final class StubTasks: UnityTasksTransport {
        var schedulesResult: Result<[UASchedule], Error> = .success([])
        var followupsResult: Result<[UAFollowup], Error> = .success([])
        var log: [String] = []
        func schedules() async throws -> [UASchedule] { log.append("list"); return try schedulesResult.get() }
        func pauseSchedule(_ id: Int) async throws { log.append("pause \(id)") }
        func resumeSchedule(_ id: Int) async throws { log.append("resume \(id)") }
        func cancelSchedule(_ id: Int) async throws { log.append("cancel \(id)") }
        func followups() async throws -> [UAFollowup] { log.append("followups"); return try followupsResult.get() }
        func cancelFollowup(_ id: Int) async throws { log.append("cancelFollowup \(id)") }
    }

    private func decode<T: Decodable>(_ t: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private let briefingJSON = #"{"conversationId":42,"messageId":900,"text":"Good morning! You have 2 meetings today.","options":[{"id":"prep","label":"Prep my 10am"},{"id":"skip","label":"Not now"}],"calendarStatus":"ok"}"#

    private func makeHome(_ stub: StubBriefing, clock: @escaping () -> Date)
        -> (UnityHomeModel, UnityAIStore, UnityLifecycleTests.FakeTransport) {
        let fake = UnityLifecycleTests.FakeTransport()
        fake.messagesByConv[42] = [UnityLifecycleTests.FakeTransport.message(900, "assistant", "Good morning! You have 2 meetings today.")]
        let defaults = UserDefaults(suiteName: "unity-tabs-\(UUID().uuidString)")!
        let store = UnityAIStore(client: fake, defaults: defaults, scope: "t", briefing: stub)
        let home = UnityHomeModel(store: store, briefingClient: stub, now: clock)
        return (home, store, fake)
    }

    /// Mirrors UnityAIRootView's scenePhase hook: build-138 lifecycle first, then the briefing.
    private func becomeActive(_ home: UnityHomeModel) async {
        home.store.scenePhaseChanged(active: false)
        home.store.scenePhaseChanged(active: true)
        await home.checkBriefing(reason: "foreground")
    }

    // MARK: (a) tab structure

    func testThreeTabsInOrderWithUnityDefault() {
        XCTAssertEqual(UnityTab.allCases, [.chats, .unity, .tasks])
        XCTAssertEqual(UnityTab.allCases.map { $0.title }, ["Chats", "Unity", "Tasks"])
        XCTAssertEqual(UnityTab.allCases.map { $0.systemImage }, ["bubble.left.and.bubble.right", "sparkles", "checklist"])
        XCTAssertEqual(UnityTab.defaultTab, .unity)
        XCTAssertEqual(UnityTab.allCases.filter { $0.isProminent }, [.unity], "only the center tab is prominent")
        let (home, _, _) = makeHome(StubBriefing(.success(UABriefing(empty: true))), clock: Date.init)
        XCTAssertEqual(home.selection, .unity)
        XCTAssertGreaterThan(UnityTabLabel.prominentSymbol("sparkles").size.width, 20, "prominent symbol renders larger than a stock tab glyph")
    }

    // MARK: (b) briefing store

    func testBriefingSelectsUnityAndOpensConversationOnceWithinTenMinutes() async throws {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let stub = StubBriefing(.success(try decode(UABriefing.self, briefingJSON)))
        let (home, store, _) = makeHome(stub, clock: { now })
        home.selection = .tasks

        await becomeActive(home)
        XCTAssertEqual(stub.calls, 1)
        XCTAssertEqual(home.selection, .unity)
        XCTAssertEqual(store.conversation?.id, 42)
        XCTAssertEqual(home.briefingPresentations, 1)
        let optionItems = store.items.compactMap { item -> [UABriefingOption]? in
            if case .options(_, let o) = item { return o }; return nil
        }
        XCTAssertEqual(optionItems.count, 1)
        XCTAssertEqual(optionItems.first?.map { $0.label }, ["Prep my 10am", "Not now"])
        let assistantTexts = store.items.compactMap { item -> String? in
            if case .message(_, "assistant", let t) = item { return t }; return nil
        }
        XCTAssertEqual(assistantTexts, ["Good morning! You have 2 meetings today."], "persisted message not duplicated")

        // Second activation 5 min later: debounced, nothing refetched or re-opened.
        home.selection = .chats
        now = now.addingTimeInterval(5 * 60)
        await becomeActive(home)
        XCTAssertEqual(stub.calls, 1)
        XCTAssertEqual(home.selection, .chats)
        XCTAssertEqual(home.briefingPresentations, 1)

        // 11 min after the first: refetched, but the same briefing message is not re-presented.
        now = now.addingTimeInterval(6 * 60)
        await becomeActive(home)
        XCTAssertEqual(stub.calls, 2)
        XCTAssertEqual(home.selection, .chats)
        XCTAssertEqual(home.briefingPresentations, 1)
    }

    func testEmptyBriefingChangesNothing() async {
        let stub = StubBriefing(.success(UABriefing(empty: true)))
        let (home, store, _) = makeHome(stub, clock: Date.init)
        home.selection = .tasks
        await becomeActive(home)
        XCTAssertEqual(stub.calls, 1)
        XCTAssertEqual(home.selection, .tasks)
        XCTAssertNil(store.conversation)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(home.briefingPresentations, 0)
    }

    func testBriefingFailureIsSilent() async {
        let stub = StubBriefing(.failure(UnityWebSessionError.http(404, nil, "Not found")))
        let (home, store, _) = makeHome(stub, clock: Date.init)
        home.selection = .chats
        await becomeActive(home)
        XCTAssertEqual(stub.calls, 1)
        XCTAssertEqual(home.selection, .chats)
        XCTAssertNil(store.banner, "no banner for a failed briefing")
        XCTAssertFalse(store.isOffline)
    }

    func testBriefingOptionPostsIdAndShowsProposalCard() async throws {
        let stub = StubBriefing(.success(try decode(UABriefing.self, briefingJSON)))
        stub.optionResponse = try decode(UABriefingOptionResponse.self, #"{"proposal":{"proposal_id":77,"run_id":null,"action":"calendar.create","label":"Add prep block","class":"W2","status":"pending","button_only":true}}"#)
        let (home, store, _) = makeHome(stub, clock: Date.init)
        await home.checkBriefing(reason: "sign-in")
        guard let itemID = store.items.first(where: { if case .options = $0 { return true }; return false })?.id else {
            return XCTFail("options row missing")
        }
        await store.chooseBriefingOption(UABriefingOption(id: "prep", label: "Prep my 10am"), itemID: itemID)
        XCTAssertEqual(stub.optionCalls, ["prep"])
        XCTAssertFalse(store.items.contains { $0.id == itemID }, "option row consumed")
        XCTAssertTrue(store.items.contains { $0.id == "p77" }, "proposal card rendered through the normal confirm flow")
        XCTAssertNil(store.busyOptionsItemID)
    }

    // MARK: (c) Tasks mapping

    func testTasksMapSchedulesWatchesAndSends() {
        let schedules = [
            UASchedule(id: 1, title: "Morning claims", cadence: .object(["kind": .string("daily")]), cadence_text: "Every day at 8:00",
                       status: "active", running: false, next_run_text: "Jan 3, 8:00 AM ET"),
            UASchedule(id: 2, title: "Friday check", cadence: .object(["kind": .string("weekly")]), status: "paused"),
            UASchedule(id: 3, title: "Old one", cadence: .object(["kind": .string("daily")]), status: "cancelled"),
            UASchedule(id: 4, title: nil, prompt: "Summarize visits", cadence: .object(["kind": .string("hourly")]), status: "active", running: true, last_status: "failed"),
            UASchedule(id: 5, title: "Send the memo", cadence: .object(["kind": .string("once")]), status: "active"),
        ]
        let f = { (id: Int, status: String) in
            UAFollowup(id: id, recipient_email: "e\(id)@x.com", recipient_name: id == 10 ? "Ellie" : nil, subject: "S\(id)",
                       status: status, due_at: nil, sent_at: nil, replied_at: nil, conversation_id: nil)
        }
        let sections = UnityTasksViewModel.map(schedules: schedules, followups: [f(10, "active"), f(11, "due_notified"), f(12, "replied"), f(13, "cancelled")])
        XCTAssertEqual(sections.map { $0.kind }, [.scheduled, .recurring, .followup, .scheduledSend])

        let scheduled = sections[0].rows
        XCTAssertEqual(scheduled.map { $0.id }, ["s5"])
        XCTAssertEqual(scheduled[0].actions, [.pause, .cancel])

        let recurring = sections[1].rows
        XCTAssertEqual(recurring.map { $0.id }, ["s1", "s2", "s4"], "cancelled schedules hidden")
        XCTAssertEqual(recurring[0].status, "Next: Jan 3, 8:00 AM ET")
        XCTAssertEqual(recurring[0].actions, [.pause, .cancel])
        XCTAssertEqual(recurring[1].status, "Paused")
        XCTAssertEqual(recurring[1].actions, [.resume, .cancel])
        XCTAssertEqual(recurring[2].status, "Running now")
        XCTAssertEqual(recurring[2].title, "Summarize visits", "falls back to the prompt")
        XCTAssertTrue(recurring[2].detail?.contains("didn't finish") == true)

        let watches = sections[2].rows
        XCTAssertEqual(watches.map { $0.id }, ["f10", "f11"], "only watches still waiting on a reply")
        XCTAssertEqual(watches[0].status, "Waiting for a reply")
        XCTAssertEqual(watches[0].detail, "To Ellie")
        XCTAssertEqual(watches[1].detail, "To e11@x.com")
        XCTAssertTrue(watches[1].status.hasPrefix("No reply yet"))
        XCTAssertTrue(watches.allSatisfy { $0.actions == [.cancel] }, "watches: cancel only (no pause route)")

        XCTAssertTrue(sections[3].rows.isEmpty)
        XCTAssertEqual(sections[3].unavailableText, UnityTasksViewModel.sendsUnavailable, "no scheduled-send route → not available")

        XCTAssertTrue(UnityTasksViewModel.row(for: f(12, "replied")).actions.isEmpty, "replied → no actions (\"—\")")
    }

    func testTasksViewModelRefreshActionsAndUnavailable() async {
        let stub = StubTasks()
        stub.schedulesResult = .success([UASchedule(id: 7, title: "Daily", cadence: .object(["kind": .string("daily")]), status: "active")])
        stub.followupsResult = .failure(UnityWebSessionError.http(403, nil, "forbidden"))
        let vm = UnityTasksViewModel(client: stub)
        await vm.refresh()
        XCTAssertTrue(vm.loadedOnce)
        XCTAssertEqual(vm.sections[1].rows.map { $0.id }, ["s7"])
        XCTAssertEqual(vm.sections[2].unavailableText, "Your account can't use email follow-ups.")
        XCTAssertFalse(vm.isEmpty)

        await vm.perform(.pause, on: vm.sections[1].rows[0])
        XCTAssertEqual(stub.log.filter { $0.hasPrefix("pause") }, ["pause 7"])
        // Unsupported action is never sent.
        await vm.perform(.resume, on: vm.sections[1].rows[0])
        XCTAssertFalse(stub.log.contains("resume 7"))

        let empty = UnityTasksViewModel(client: StubTasks())
        await empty.refresh()
        XCTAssertTrue(empty.isEmpty)
    }
}
