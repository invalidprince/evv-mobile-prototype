import Foundation

// Unity AI (2027-01-01) — typed wrapper over the dashboard /ai router. Paths, bodies
// and response shapes are copied from public/js/ai-assistant.js (the web bubble) so
// the phone is a faithful second client of the same agent, not a parallel API.

/// Build 138: the surface UnityAIStore needs, as a protocol so the lifecycle
/// state machine (background / foreground / transport loss) is unit-testable
/// with a fake transport. UnityAIClient is the only production conformer.
protocol UnityAITransport {
    func listConversations() async throws -> [UAConversation]
    func createConversation() async throws -> UAConversation
    func messages(conversationID: Int) async throws -> UAMessagesResponse
    func deleteConversation(_ id: Int) async throws
    func sendChat(conversationID: Int?, message: String) async throws -> (status: Int, body: UAChatResponse)
    func run(_ id: Int) async throws -> UARun
    func runs() async throws -> [UARun]
    func events(runID: Int, after: Int, limit: Int) async throws -> UARunEventsResponse
    func cancel(runID: Int) async throws -> UACancelResponse
    func proposals(runID: Int) async throws -> UAProposalsForRunResponse
    func fetchProposal(_ id: Int) async throws -> UAProposalFetchResponse
    func confirm(proposalID: Int, nonce: String) async throws -> UAProposalActionResponse
    func reject(proposalID: Int) async throws -> UAProposalActionResponse
    func undo(proposalID: Int) async throws -> UAProposalActionResponse
    func prefs() async throws -> UAPrefs
    func updatePrefs(_ patch: UnityAIClient.PrefsPatch) async throws -> UAPrefs
    func refreshStyle() async throws -> UAPrefs
    func sendTestPush() async throws -> UAPushTestResponse
    func followups() async throws -> [UAFollowup]
    func cancelFollowup(_ id: Int) async throws
}

extension UnityAITransport {
    func events(runID: Int, after: Int) async throws -> UARunEventsResponse {
        try await events(runID: runID, after: after, limit: 200)
    }
}

struct UnityAIClient: UnityAITransport {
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

// MARK: - Notifications & mailbox watches (build 46, 2027-01-01)
//
// Server: evv-poc v0.4.901 unity-watches.js, routes under /ai/me/* on the same
// dashboard session. Every call is self-scoped to the signed-in Unity user.

struct UAPrefs: Codable, Equatable {
    var completion_push: Bool
    var inbox_watch: Bool
    var inbox_interval_min: Int
    var quiet_start_hour: Int?
    var quiet_end_hour: Int?
    var followup_watch: Bool
    var followup_hours: Int
    var style_learning: Bool
    var style_updated_at: String?
    var style_sample_count: Int?
    var style_summary: [String]?
    var inbox_checked_at: String?
    var devices: Int?
    var push_configured: Bool?
    /// v0.4.906: 'connected' | 'reconnect' | 'unknown'; v0.4.907 may say 'granted' /
    /// 'needs_access'. Optional so older servers still decode.
    var google_calendar: String?
    /// v0.4.907: 'granted' | 'needs_access' | 'unknown' (preferred when present).
    var google_calendar_access: String?

    /// Build 140: More → Unity → "Google Calendar access — Granted / Give access".
    var calendarAccessGranted: Bool {
        if let a = google_calendar_access?.lowercased(), a == "granted" || a == "needs_access" { return a == "granted" }
        switch (google_calendar ?? "").lowercased() {
        case "connected", "granted", "ok", "yes", "true": return true
        default: return false
        }
    }

    static let placeholder = UAPrefs(completion_push: true, inbox_watch: false, inbox_interval_min: 15, quiet_start_hour: nil,
                                     quiet_end_hour: nil, followup_watch: false, followup_hours: 48, style_learning: false,
                                     style_updated_at: nil, style_sample_count: 0, style_summary: [], inbox_checked_at: nil,
                                     devices: 0, push_configured: false)
}

struct UAFollowup: Codable, Identifiable, Equatable {
    let id: Int
    let recipient_email: String
    let recipient_name: String?
    let subject: String
    let status: String
    let due_at: String?
    let sent_at: String?
    let replied_at: String?
    let conversation_id: Int?
}

struct UAFollowupsResponse: Codable { let followups: [UAFollowup] }
struct UAPushTestResponse: Codable { let status: String?; let sent: Int?; let devices: Int? }

extension UnityAIClient {
    /// Flat JSON patch; only the keys present are changed server-side.
    struct PrefsPatch: Encodable {
        var completion_push: Bool?
        var inbox_watch: Bool?
        var inbox_interval_min: Int?
        var quiet_start_hour: Int??
        var quiet_end_hour: Int??
        var followup_watch: Bool?
        var followup_hours: Int?
        var style_learning: Bool?

        enum CodingKeys: String, CodingKey { case completion_push, inbox_watch, inbox_interval_min, quiet_start_hour, quiet_end_hour, followup_watch, followup_hours, style_learning }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            if let v = completion_push { try c.encode(v, forKey: .completion_push) }
            if let v = inbox_watch { try c.encode(v, forKey: .inbox_watch) }
            if let v = inbox_interval_min { try c.encode(v, forKey: .inbox_interval_min) }
            if let v = quiet_start_hour { try c.encode(v, forKey: .quiet_start_hour) }   // Int?? → encodes null when inner nil
            if let v = quiet_end_hour { try c.encode(v, forKey: .quiet_end_hour) }
            if let v = followup_watch { try c.encode(v, forKey: .followup_watch) }
            if let v = followup_hours { try c.encode(v, forKey: .followup_hours) }
            if let v = style_learning { try c.encode(v, forKey: .style_learning) }
        }
    }

    func prefs() async throws -> UAPrefs {
        let r = try await session.request("GET", "/ai/me/unity-prefs")
        return try session.decode(UAPrefs.self, from: r)
    }

    func updatePrefs(_ patch: PrefsPatch) async throws -> UAPrefs {
        let r = try await session.request("PUT", "/ai/me/unity-prefs", body: patch)
        return try session.decode(UAPrefs.self, from: r)
    }

    func refreshStyle() async throws -> UAPrefs {
        let r = try await session.request("POST", "/ai/me/unity-prefs/style/refresh", body: [String: String]())
        return try session.decode(UAPrefs.self, from: r)
    }

    func registerPushToken(_ token: String, environment: String, bundleId: String) async throws {
        let r = try await session.request("POST", "/ai/me/push-token",
                                          body: ["token": token, "environment": environment, "bundleId": bundleId])
        _ = try session.decode(UAOkResponse.self, from: r)
    }

    func removePushToken(_ token: String) async throws {
        let r = try await session.request("POST", "/ai/me/push-token/remove", body: ["token": token], retrying: false)
        _ = try session.decode(UAOkResponse.self, from: r)
    }

    func sendTestPush() async throws -> UAPushTestResponse {
        let r = try await session.request("POST", "/ai/me/push-test", body: [String: String]())
        return try session.decode(UAPushTestResponse.self, from: r)
    }

    func followups() async throws -> [UAFollowup] {
        let r = try await session.request("GET", "/ai/me/followups")
        return try session.decode(UAFollowupsResponse.self, from: r).followups
    }

    func cancelFollowup(_ id: Int) async throws {
        let r = try await session.request("POST", "/ai/me/followups/\(id)/cancel", body: [String: String]())
        _ = try session.decode(UAOkResponse.self, from: r)
    }
}


// MARK: - Briefing + Tasks (build 139, 2027-01-02)
//
// Separate small protocols (not UnityAITransport) so existing fakes keep
// compiling and the new view models are testable with tiny stubs.

protocol UnityBriefingTransport {
    /// force=true → GET /ai/me/briefing?force=1 (bypasses the server's 10-min
    /// idempotency; used right after Google access is granted).
    func briefing(force: Bool) async throws -> UABriefing
    func chooseBriefingOption(_ optionID: String) async throws -> UABriefingOptionResponse
}

extension UnityBriefingTransport {
    func briefing() async throws -> UABriefing { try await briefing(force: false) }
}

/// Build 140: "Give access" — mint the one-time Google access link for this user.
protocol UnityAccessTransport {
    func googleAccessLink(scope: String) async throws -> UAGoogleAccessLink
}

protocol UnityTasksTransport {
    func schedules() async throws -> [UASchedule]
    func pauseSchedule(_ id: Int) async throws
    func resumeSchedule(_ id: Int) async throws
    func cancelSchedule(_ id: Int) async throws
    func followups() async throws -> [UAFollowup]
    func cancelFollowup(_ id: Int) async throws
    /// Build 140: agent runs parked on the user (waiting_input / waiting_confirmation).
    func waitingRuns() async throws -> [UARun]
}

extension UnityTasksTransport {
    func waitingRuns() async throws -> [UARun] { [] }
    /// Build 141: "Unity did this" log (pilot users; empty for everyone else).
    func agentActions() async throws -> [UAAgentAction] { [] }
}

/// Build 141: the autonomy switch (Settings → Unity). Pilot users only; the server owns the default.
protocol UnityAgentSettingsTransport {
    func agentSettings() async throws -> UAAgentSettings
    func setAgentAutonomy(_ mode: String) async throws -> UAAgentAutonomyResponse
}

extension UnityAIClient: UnityAgentSettingsTransport {
    func agentSettings() async throws -> UAAgentSettings {
        let r = try await session.request("GET", "/ai/me/agent/settings")
        return try session.decode(UAAgentSettings.self, from: r)
    }

    func setAgentAutonomy(_ mode: String) async throws -> UAAgentAutonomyResponse {
        let r = try await session.request("PUT", "/ai/me/agent/settings", body: ["autonomy": mode])
        return try session.decode(UAAgentAutonomyResponse.self, from: r)
    }
}

extension UnityAIClient: UnityBriefingTransport, UnityTasksTransport, UnityAccessTransport {
    func agentActions() async throws -> [UAAgentAction] {
        let r = try await session.request("GET", "/ai/me/agent/actions")
        return try session.decode(UAAgentActionsResponse.self, from: r).actions
    }

    func briefing(force: Bool) async throws -> UABriefing {
        let r = try await session.request("GET", "/ai/me/briefing",
                                          query: force ? [URLQueryItem(name: "force", value: "1")] : [])
        return try session.decode(UABriefing.self, from: r)
    }

    func googleAccessLink(scope: String) async throws -> UAGoogleAccessLink {
        let r = try await session.request("POST", "/ai/me/google-connect-token", body: ["scope": scope])
        return try session.decode(UAGoogleAccessLink.self, from: r)
    }

    func waitingRuns() async throws -> [UARun] {
        try await runs().filter { $0.isParked && $0.mine == true }
    }

    func chooseBriefingOption(_ optionID: String) async throws -> UABriefingOptionResponse {
        let r = try await session.request("POST", "/ai/me/briefing/option", body: ["optionId": optionID])
        return try session.decode(UABriefingOptionResponse.self, from: r)
    }

    // agent-schedules.js mountRoutes(router, '/schedules') on the /ai router.
    func schedules() async throws -> [UASchedule] {
        let r = try await session.request("GET", "/ai/schedules")
        return try session.decode(UASchedulesResponse.self, from: r).schedules
    }

    func pauseSchedule(_ id: Int) async throws {
        let r = try await session.request("POST", "/ai/schedules/\(id)/pause", body: [String: String]())
        _ = try session.decode(JSONValue.self, from: r)
    }

    func resumeSchedule(_ id: Int) async throws {
        let r = try await session.request("POST", "/ai/schedules/\(id)/resume", body: [String: String]())
        _ = try session.decode(JSONValue.self, from: r)
    }

    /// DELETE = server-side cancel (status → cancelled; not resumable).
    func cancelSchedule(_ id: Int) async throws {
        let r = try await session.request("DELETE", "/ai/schedules/\(id)")
        _ = try session.decode(JSONValue.self, from: r)
    }
}
