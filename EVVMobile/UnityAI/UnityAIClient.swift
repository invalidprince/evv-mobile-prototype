import Foundation

// Unity AI (2027-01-01) — typed wrapper over the dashboard /ai router. Paths, bodies
// and response shapes are copied from public/js/ai-assistant.js (the web bubble) so
// the phone is a faithful second client of the same agent, not a parallel API.

struct UnityAIClient {
    let session: UnityWebSession

    init(session: UnityWebSession = .shared) { self.session = session }

    // MARK: Conversations

    func listConversations() async throws -> [UAConversation] {
        let r = try await session.request("GET", "/ai/conversations")
        return try session.decode(UAConversationsResponse.self, from: r).conversations
    }

    func createConversation() async throws -> UAConversation {
        let r = try await session.request("POST", "/ai/conversations", body: [String: String]())
        return try session.decode(UAConversationCreateResponse.self, from: r).conversation
    }

    func messages(conversationID: Int) async throws -> UAMessagesResponse {
        let r = try await session.request("GET", "/ai/conversations/\(conversationID)/messages")
        return try session.decode(UAMessagesResponse.self, from: r)
    }

    func deleteConversation(_ id: Int) async throws {
        let r = try await session.request("DELETE", "/ai/conversations/\(id)")
        _ = try session.decode(UAOkResponse.self, from: r)
    }

    // MARK: Chat

    struct ChatBody: Encodable {
        let conversation_id: Int?
        let message: String
        let page_context: PageContext
        struct PageContext: Encodable { let path: String; let client: String }
    }

    /// Returns the decoded body plus the HTTP status (200 = answered, 202 = run queued).
    func sendChat(conversationID: Int?, message: String) async throws -> (status: Int, body: UAChatResponse) {
        let body = ChatBody(conversation_id: conversationID, message: message,
                            page_context: .init(path: "/ios/unity-ai", client: "ios"))
        let r = try await session.request("POST", "/ai/chat", body: body)
        let decoded = try session.decode(UAChatResponse.self, from: r)
        return (r.status, decoded)
    }

    // MARK: Runs

    func run(_ id: Int) async throws -> UARun {
        let r = try await session.request("GET", "/ai/runs/\(id)")
        return try session.decode(UARunResponse.self, from: r).run
    }

    func runs() async throws -> [UARun] {
        let r = try await session.request("GET", "/ai/runs")
        return try session.decode(UARunsResponse.self, from: r).runs
    }

    func events(runID: Int, after: Int, limit: Int = 200) async throws -> UARunEventsResponse {
        let r = try await session.request("GET", "/ai/runs/\(runID)/events",
                                          query: [.init(name: "after", value: String(after)),
                                                  .init(name: "limit", value: String(limit))])
        return try session.decode(UARunEventsResponse.self, from: r)
    }

    func cancel(runID: Int) async throws -> UACancelResponse {
        let r = try await session.request("POST", "/ai/runs/\(runID)/cancel", body: [String: String]())
        return try session.decode(UACancelResponse.self, from: r)
    }

    // MARK: Proposals (server-gated confirmations)

    func proposals(runID: Int) async throws -> UAProposalsForRunResponse {
        let r = try await session.request("GET", "/ai/runs/\(runID)/proposals")
        return try session.decode(UAProposalsForRunResponse.self, from: r)
    }

    /// Fresh view + fresh nonce. Call IMMEDIATELY before confirm; nonces are
    /// single-use and short-lived, exactly like the dashboard.
    func fetchProposal(_ id: Int) async throws -> UAProposalFetchResponse {
        let r = try await session.request("GET", "/ai/proposals/\(id)")
        return try session.decode(UAProposalFetchResponse.self, from: r)
    }

    func confirm(proposalID: Int, nonce: String) async throws -> UAProposalActionResponse {
        let r = try await session.request("POST", "/ai/proposals/\(proposalID)/confirm", body: ["nonce": nonce])
        return try session.decode(UAProposalActionResponse.self, from: r)
    }

    func reject(proposalID: Int) async throws -> UAProposalActionResponse {
        let r = try await session.request("POST", "/ai/proposals/\(proposalID)/reject", body: [String: String]())
        return try session.decode(UAProposalActionResponse.self, from: r)
    }

    func undo(proposalID: Int) async throws -> UAProposalActionResponse {
        let r = try await session.request("POST", "/ai/proposals/\(proposalID)/undo", body: [String: String]())
        return try session.decode(UAProposalActionResponse.self, from: r)
    }
}

struct UAOkResponse: Codable { let ok: Bool? }
