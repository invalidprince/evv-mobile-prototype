import XCTest
@testable import EVVMobile

// Build 142 — lost-chat regression (Nick, TestFlight build 51, 2027-01-02 12:45):
// "I went into a chat and then I went back and there's nothing in there."
// Root cause: the compose button sat top-left where iOS puts Back; tapping it
// created an EMPTY server conversation (live conv 176, 0 messages, untitled),
// made it current, and the start screen replaced the brief and his history.
//
// The store must: keep history across navigating away and back (store state is
// not tied to the view), reopen the LAST REAL conversation with its history on
// relaunch, never create a server conversation for an untouched draft, never
// let a draft overwrite the remembered last conversation, and always offer the
// way back from an empty draft.
@MainActor
final class UnityLostChatTests: XCTestCase {

    final class ListingTransport: UnityLifecycleTests.FakeTransport {
        var convs: [UAConversation] = []
        var createCalls = 0
        override func listConversations() async throws -> [UAConversation] { convs }
        override func createConversation() async throws -> UAConversation {
            createCalls += 1
            let c = UnityLifecycleTests.FakeTransport.decode(UAConversation.self, "{\"id\":900,\"title\":null}")
            convs.insert(c, at: 0)
            return c
        }
    }

    private func conv(_ id: Int, _ title: String) -> UAConversation {
        UnityLifecycleTests.FakeTransport.decode(UAConversation.self, "{\"id\":\(id),\"title\":\"\(title)\",\"updated_at\":\"2027-01-02T17:42:00Z\"}")
    }
    private func transcript(_ s: UnityAIStore) -> [String] {
        s.items.compactMap { if case .message(_, _, let t) = $0 { return t }; return nil }
    }
    private func makeTransport() -> ListingTransport {
        let t = ListingTransport()
        t.convs = [conv(173, "Good morning — Saturday, Jan 2"), conv(165, "Run 21 task")]
        t.messagesByConv[173] = [UnityLifecycleTests.FakeTransport.message(465, "assistant", "Brief: Ellie replied about Monday."),
                                 UnityLifecycleTests.FakeTransport.message(466, "user", "thanks")]
        t.messagesByConv[165] = [UnityLifecycleTests.FakeTransport.message(400, "user", "older chat")]
        return t
    }

    func testBootReopensLastConversationWithHistory_andSurvivesNavigatingAway() async {
        let d = UserDefaults(suiteName: "unity-lostchat-\(UUID().uuidString)")!
        let t = makeTransport()
        let store = UnityAIStore(client: t, defaults: d, scope: "t")
        await store.boot()
        XCTAssertEqual(store.conversation?.id, 173, "no saved id → most recent conversation")
        XCTAssertEqual(transcript(store), ["Brief: Ellie replied about Monday.", "thanks"])

        // Chats → open the older chat → Unity → Tasks → back: the store is the single
        // source of truth, the tab switch does not touch it.
        let home = UnityHomeModel(store: store)
        await home.openFromChats(t.convs[1])
        XCTAssertEqual(home.selection, .unity)
        XCTAssertEqual(store.conversation?.id, 165)
        XCTAssertEqual(transcript(store), ["older chat"])
        home.selection = .tasks
        home.selection = .chats
        home.selection = .unity
        XCTAssertEqual(store.conversation?.id, 165, "coming back must not reset the conversation")
        XCTAssertEqual(transcript(store), ["older chat"], "history still there after the tab round-trip")
        XCTAssertFalse(store.items.isEmpty)
    }

    func testRelaunchReopensTheSameConversationWithHistory() async {
        let d = UserDefaults(suiteName: "unity-lostchat-\(UUID().uuidString)")!
        let t = makeTransport()
        let first = UnityAIStore(client: t, defaults: d, scope: "t")
        await first.boot()
        await first.open(t.convs[1]) // user was reading the older chat
        XCTAssertEqual(first.conversation?.id, 165)

        // Kill + relaunch = a brand-new store over the same UserDefaults.
        let relaunched = UnityAIStore(client: t, defaults: d, scope: "t")
        XCTAssertNil(relaunched.conversation)
        await relaunched.boot()
        XCTAssertEqual(relaunched.conversation?.id, 165, "relaunch reopens the last conversation, not the newest")
        XCTAssertEqual(transcript(relaunched), ["older chat"], "…with its full history")
    }

    func testComposeIsALocalDraft_neverCreatesOrForgetsTheLastChat() async {
        let d = UserDefaults(suiteName: "unity-lostchat-\(UUID().uuidString)")!
        let t = makeTransport()
        let store = UnityAIStore(client: t, defaults: d, scope: "t")
        await store.boot()
        XCTAssertEqual(store.conversation?.id, 173)

        await store.newChat() // the accidental "back" tap
        XCTAssertNil(store.conversation)
        XCTAssertTrue(store.items.isEmpty, "draft shows the start screen")
        XCTAssertEqual(t.createCalls, 0, "an untouched draft must NOT create a server conversation")
        XCTAssertEqual(store.conversations.map(\.id), [173, 165], "no empty untitled chat in the list")
        XCTAssertEqual(store.lastOpenedConversation?.id, 173, "the draft offers the way back to the last real chat")

        // Relaunch from the draft: the last REAL conversation comes back with history.
        let relaunched = UnityAIStore(client: t, defaults: d, scope: "t")
        await relaunched.boot()
        XCTAssertEqual(relaunched.conversation?.id, 173)
        XCTAssertEqual(transcript(relaunched), ["Brief: Ellie replied about Monday.", "thanks"])
    }

    func testBackFromDraftRestoresHistory() async {
        let d = UserDefaults(suiteName: "unity-lostchat-\(UUID().uuidString)")!
        let t = makeTransport()
        let store = UnityAIStore(client: t, defaults: d, scope: "t")
        await store.boot()
        await store.newChat()
        guard let back = store.lastOpenedConversation else { return XCTFail("no way back offered") }
        await store.open(back)
        XCTAssertEqual(store.conversation?.id, 173)
        XCTAssertEqual(transcript(store), ["Brief: Ellie replied about Monday.", "thanks"])
        XCTAssertNil(store.lastOpenedConversation, "only an empty draft offers Back")
    }

    func testDraftSendCreatesTheConversationOnTheServer_thenRemembersIt() async {
        let d = UserDefaults(suiteName: "unity-lostchat-\(UUID().uuidString)")!
        let t = makeTransport()
        let store = UnityAIStore(client: t, defaults: d, scope: "t")
        await store.boot()
        await store.newChat()
        t.sendBehaviour = {
            let body = UnityLifecycleTests.FakeTransport.decode(UAChatResponse.self, "{\"conversation_id\":901,\"title\":\"Pong\",\"message\":{\"id\":1,\"role\":\"assistant\",\"content\":\"pong\"}}")
            return (200, body)
        }
        await store.send("ping")
        XCTAssertEqual(store.conversation?.id, 901, "first message of a draft adopts the server's new conversation")
        XCTAssertEqual(d.object(forKey: "unityai.t.lastConversation") as? Int ?? d.integer(forKey: "unityai.t.lastConversation"), 901)
        XCTAssertEqual(transcript(store), ["ping", "pong"])
    }
}
