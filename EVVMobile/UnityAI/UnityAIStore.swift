import Foundation
import SwiftUI

// Unity AI (2027-01-01) — the chat state machine. Mirrors the dashboard bubble
// (public/js/ai-assistant.js): send → 200 answer or 202 run → poll run events until
// the run is terminal or parked (waiting_input / waiting_confirmation) → render
// proposals as server-gated cards. The phone never decides anything about
// permissions or actions: it shows what the server emits and relays taps back.

enum UAChatItem: Identifiable, Equatable {
    case message(id: String, role: String, text: String)
    case partial(id: String, text: String)
    case note(id: String, kind: String, text: String)
    case proposal(UAProposal)
    case ask(id: String, question: String, choices: [String])
    case error(id: String, text: String)

    var id: String {
        switch self {
        case .message(let id, _, _), .partial(let id, _), .note(let id, _, _), .ask(let id, _, _), .error(let id, _): return id
        case .proposal(let p): return "p\(p.proposal_id)"
        }
    }
}

struct UAPlanStep: Equatable, Identifiable {
    let text: String
    let status: String
    var id: String { text }
}

@MainActor
final class UnityAIStore: ObservableObject {
    // Conversation
    @Published var conversations: [UAConversation] = []
    @Published var conversation: UAConversation?
    @Published var items: [UAChatItem] = []
    @Published var isLoadingHistory = false

    // Run
    @Published var run: UARun?
    @Published var isBusy = false
    @Published var statusText: String?
    @Published var plan: [UAPlanStep] = []
    @Published var partialText: String?

    // Errors / connectivity
    @Published var banner: String?
    @Published var isOffline = false
    @Published var sessionLost = false
    @Published var busyProposalIDs: Set<Int> = []

    var lastUserMessage: String?
    /// DEBUG-only canned transcript (UI tests / screenshots); never talks to the server.
    private(set) var isPreview = false
    private(set) var pollTask: Task<Void, Never>?
    private var lastSeq = 0
    private var seenProposalIDs: Set<Int> = []
    private let client: UnityAIClient
    private let defaults: UserDefaults
    private let scopeKey: String

    init(client: UnityAIClient = UnityAIClient(), defaults: UserDefaults = .standard, scope: String = "") {
        self.client = client
        self.defaults = defaults
        self.scopeKey = "unityai.\(scope.isEmpty ? "default" : scope)"
    }

    // MARK: Persistence (which conversation / run to resume on relaunch)

    private var lastConversationKey: String { scopeKey + ".lastConversation" }
    private var lastRunKey: String { scopeKey + ".lastRun" }

    var canSend: Bool { !isBusy || (run?.status == "waiting_confirmation") || (run?.status == "waiting_input") }

    // MARK: Boot

    #if DEBUG
    /// Canned transcript for UI tests and screenshots (`-unityai-preview` launch arg).
    static func preview() -> UnityAIStore {
        let s = UnityAIStore(defaults: UserDefaults(suiteName: "unityai-preview")!, scope: "preview")
        s.isPreview = true
        s.conversation = UAConversation(id: 1, title: "Thursday visits for J. Doe", created_at: nil, updated_at: nil)
        s.conversations = [s.conversation!]
        s.items = [
            .message(id: "u1", role: "user", text: "What visits does J. Doe have on Thursday, and move the 8am one to 9am."),
            .message(id: "a1", role: "assistant", text: "J. Doe has **two visits** on Thursday:\n\n- 08:00–10:00 HCBS with M. Smith\n- 14:00–16:00 Respite with A. Lee\n\nI've prepared the change below — confirm and I'll apply it.\n\n```\nvisit 123: 08:00 → 09:00\n```"),
            .proposal(UAProposal(proposal_id: 31, run_id: 7, action: "visits.update_times", label: "Change visit times", class: "W2",
                                 preview: UAProposalPreview(summary: "Move **visit 123** to 9:00–11:00", fields: .array([.array([.string("Visit"), .string("#123")]), .array([.string("Date"), .string("Thursday")])]),
                                                            diff: [UAProposalDiff(field: "start", from: .string("08:00"), to: .string("09:00"))], rows: nil, sideEffects: ["Claim will be re-queued"]),
                                 escalated_because: ["touches billed visit"], status: "pending", button_only: false, undo_until: nil, undo_of: nil, result: nil)),
            .ask(id: "q1", question: "Should I also notify M. Smith?", choices: ["Yes", "No"])
        ]
        if ProcessInfo.processInfo.arguments.contains("-unityai-fixtures") {
            // Rendering regression fixtures (table + Details drawer, bullets + bold).
            s.items = [
                .message(id: "fu1", role: "user", text: "How are December claims looking?"),
                .message(id: "fa1", role: "assistant", text: UnityMarkdownFixtures.claimsReport),
                .message(id: "fu2", role: "user", text: "Triage my inbox"),
                .message(id: "fa2", role: "assistant", text: UnityMarkdownFixtures.emailTriage)
            ]
        }
        s.run = UARun(id: 7, conversation_id: 1, status: "waiting_confirmation", plan: nil, error: nil, cancel_requested: nil, usage: nil, step_count: nil, write_count: nil, created_at: nil, finished_at: nil, mine: true)
        s.statusText = s.friendlyStatus("waiting_confirmation")
        return s
    }
    #endif

    /// Load the conversation list, reopen the last conversation, resume any run.
    func boot() async {
        if isPreview { return }
        isLoadingHistory = true
        defer { isLoadingHistory = false }
        do {
            conversations = try await client.listConversations()
            let savedID = defaults.object(forKey: lastConversationKey) as? Int
            if let saved = savedID, let c = conversations.first(where: { $0.id == saved }) {
                await open(c)
            } else if let first = conversations.first {
                await open(first)
            } else {
                conversation = nil
                items = []
            }
            clearConnectivityFlags()
        } catch {
            handle(error, context: "loading your conversations")
        }
    }

    func refreshConversations() async {
        do {
            conversations = try await client.listConversations()
            clearConnectivityFlags()
        } catch { handle(error, context: "refreshing conversations") }
    }

    /// Deep link from a tapped push (build 46): open by id even if the list
    /// hasn't loaded yet (cold start); the real title comes back with messages.
    func openConversation(id: Int) async {
        if let known = conversations.first(where: { $0.id == id }) { await open(known); return }
        await open(UAConversation(id: id, title: nil, created_at: nil, updated_at: nil))
        await refreshConversations()
    }

    func open(_ c: UAConversation) async {
        stopPolling()
        conversation = c
        UnityNotificationCenter.shared.visibleConversationID = c.id
        defaults.set(c.id, forKey: lastConversationKey)
        items = []
        plan = []
        partialText = nil
        seenProposalIDs = []
        do {
            let page = try await client.messages(conversationID: c.id)
            if let title = page.conversation?.title { conversation?.title = title }
            items = page.messages.map { .message(id: $0.stableID, role: $0.role, text: $0.displayContent) }
            clearConnectivityFlags()
            await resumeActiveRunIfAny(conversationID: c.id)
        } catch {
            handle(error, context: "loading that conversation")
        }
    }

    /// The dashboard resumes a run silently on reload; we do the same using the
    /// run list (GET /ai/runs) filtered to this conversation.
    private func resumeActiveRunIfAny(conversationID: Int) async {
        if let savedRun = defaults.object(forKey: lastRunKey) as? Int {
            if let r = try? await client.run(savedRun), r.conversation_id == conversationID, !r.isTerminal {
                await startRun(r)
                return
            }
            defaults.removeObject(forKey: lastRunKey)
        }
        if let runs = try? await client.runs(),
           let active = runs.first(where: { $0.conversation_id == conversationID && !$0.isTerminal }) {
            await startRun(active)
        }
    }

    func newChat() async {
        stopPolling()
        do {
            let c = try await client.createConversation()
            conversations.insert(c, at: 0)
            await open(c)
        } catch { handle(error, context: "starting a new chat") }
    }

    func delete(_ c: UAConversation) async {
        do {
            try await client.deleteConversation(c.id)
            conversations.removeAll { $0.id == c.id }
            if conversation?.id == c.id {
                stopPolling()
                conversation = nil
                items = []
                defaults.removeObject(forKey: lastConversationKey)
            }
        } catch { handle(error, context: "deleting that chat") }
    }

    // MARK: Send / stop / retry

    func send(_ raw: String) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        banner = nil
        lastUserMessage = text
        items.append(.message(id: "u-\(UUID().uuidString)", role: "user", text: text))
        isBusy = true
        statusText = "Thinking…"
        do {
            let (status, body) = try await client.sendChat(conversationID: conversation?.id, message: text)
            clearConnectivityFlags()
            if let cid = body.conversation_id, conversation?.id != cid {
                conversation = UAConversation(id: cid, title: body.title, created_at: nil, updated_at: nil)
                defaults.set(cid, forKey: lastConversationKey)
                await refreshConversations()
            } else if let title = body.title, !title.isEmpty {
                conversation?.title = title
            }
            if status == 202, let runID = body.run_id {
                let r = UARun(id: runID, conversation_id: body.conversation_id, status: body.status ?? "queued",
                              plan: nil, error: nil, cancel_requested: nil, usage: nil, step_count: nil,
                              write_count: nil, created_at: nil, finished_at: nil, mine: true)
                await startRun(r)
                return
            }
            // 200: the answer is in the body. Agent fast-path ALSO includes the run
            // and any proposals that were produced within the fast window.
            if let m = body.message {
                items.append(.message(id: m.stableID, role: m.role, text: m.displayContent))
            }
            if let r = body.run {
                run = r
                for p in body.proposals ?? [] { upsertProposal(p) }
                if r.pollingShouldStop && !r.isTerminal {
                    // Parked (e.g. waiting_confirmation with proposals) — keep the run
                    // visible so confirmations resume it.
                    statusText = friendlyStatus(r.status)
                    isBusy = false
                    return
                }
            }
            finishIdle()
        } catch {
            items.removeAll { if case .message(_, let role, let t) = $0 { return role == "user" && t == text && $0.id.hasPrefix("u-") } ; return false }
            if case UnityWebSessionError.http(409, let body, _) = error, let rid = body?.run_id {
                // The server says a run is still active — attach to it instead of failing.
                items.append(.message(id: "u-\(UUID().uuidString)", role: "user", text: text))
                if let r = try? await client.run(rid) { await startRun(r) } else { finishIdle() }
                return
            }
            finishIdle()
            handle(error, context: "sending your message")
            items.append(.error(id: "e-\(UUID().uuidString)", text: banner ?? "Couldn't send that."))
        }
    }

    func retryLast() async {
        guard let m = lastUserMessage else { return }
        items.removeAll { if case .error = $0 { return true }; return false }
        await send(m)
    }

    func stop() async {
        guard let r = run, !r.isTerminal else { finishIdle(); return }
        statusText = "Stopping…"
        do {
            let resp = try await client.cancel(runID: r.id)
            if let updated = resp.run { run = updated }
            if let updated = resp.run, updated.isTerminal {
                stopPolling()
                items.append(.note(id: "n-cancel-\(r.id)", kind: "cancel", text: "Stopped."))
                finishIdle()
            }
        } catch { handle(error, context: "stopping Unity") }
    }

    // MARK: Run polling (same cadence/backoff as the dashboard)

    func startRun(_ r: UARun) async {
        stopPolling()
        run = r
        lastSeq = 0
        plan = []
        partialText = nil
        isBusy = true
        statusText = friendlyStatus(r.status)
        defaults.set(r.id, forKey: lastRunKey)
        pollTask = Task { [weak self] in
            await self?.pollLoop(runID: r.id)
        }
    }

    private func pollLoop(runID: Int) async {
        var delay: Double = 1.0
        while !Task.isCancelled {
            do {
                let page = try await client.events(runID: runID, after: lastSeq)
                clearConnectivityFlags()
                for e in page.events { apply(e) }
                if let n = page.next_after { lastSeq = max(lastSeq, n) }
                else if let last = page.events.last { lastSeq = max(lastSeq, last.seq) }
                if let r = page.run { run = r; if statusText != nil { statusText = friendlyStatus(r.status) } }
                if let r = page.run, r.pollingShouldStop {
                    await finishRun(r)
                    return
                }
                delay = page.has_more == true ? 0.2 : min(delay * 1.5, 4.0)
            } catch {
                if case UnityWebSessionError.http(404, _, _) = error {
                    // Run expired server-side (dashboard treats 404 the same way).
                    run = UARun(id: runID, conversation_id: conversation?.id, status: "expired", plan: nil, error: nil,
                                cancel_requested: nil, usage: nil, step_count: nil, write_count: nil,
                                created_at: nil, finished_at: nil, mine: nil)
                    await finishRun(run!)
                    return
                }
                handle(error, context: "following Unity's progress", quiet: true)
                delay = min(delay * 2, 8.0)
            }
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        }
    }

    private func apply(_ e: UARunEvent) {
        let p = e.payload
        switch e.type {
        case "plan_update":
            if let steps = p?["plan"]?.arrayValue {
                plan = steps.compactMap { s in
                    if let t = s.stringValue { return UAPlanStep(text: t, status: "pending") }
                    if let t = s["text"]?.stringValue { return UAPlanStep(text: t, status: s["status"]?.stringValue ?? "pending") }
                    return nil
                }
            }
            statusText = "Planning…"
        case "tool_call":
            let tool = p?["tool"]?.stringValue ?? "a tool"
            statusText = "Using \(humanTool(tool))…"
        case "model_turn":
            if let t = p?["text"]?.stringValue, !t.isEmpty { partialText = t }
            statusText = "Thinking…"
        case "budget_warning":
            let exhausted = p?["exhausted"]?.boolValue ?? false
            items.append(.note(id: "n-\(e.seq)", kind: "warning",
                               text: exhausted ? "Unity hit its step budget for this run." : "Unity is close to its step budget."))
        case "ask_user":
            let q = p?["question"]?.stringValue ?? "Unity needs more information."
            let choices = p?["choices"]?.arrayValue?.compactMap { $0.stringValue } ?? []
            items.append(.ask(id: "a-\(e.seq)", question: q, choices: choices))
        case "external_job":
            let text = p?["text"]?.stringValue ?? p?["stage"]?.stringValue ?? "Waiting on an external job…"
            statusText = text
            items.append(.note(id: "n-\(e.seq)", kind: "external", text: text))
        case "proposal":
            if let data = try? JSONEncoder().encode(p), let prop = try? JSONDecoder().decode(UAProposal.self, from: data) {
                upsertProposal(prop)
            }
        case "action_executed", "action_failed", "rejection":
            if let pid = p?["proposal_id"]?.doubleValue { refreshProposal(Int(pid)) }
            let msg = p?["message"]?.stringValue ?? p?["evidence"]?.stringValue
            if let msg = msg, !msg.isEmpty {
                items.append(.note(id: "n-\(e.seq)", kind: e.type, text: msg))
            }
        case "cancel":
            statusText = "Stopping…"
        case "final":
            partialText = nil
            let fin = UAFinalEvent(payload: p)
            if let t = fin.displayContent {
                items.append(.message(id: "f-\(e.seq)", role: "assistant", text: t))
            } else if let err = fin.error, !err.isEmpty {
                items.append(.error(id: "e-\(e.seq)", text: humanRunError(err)))
            }
        default:
            break
        }
    }

    private func finishRun(_ r: UARun) async {
        stopPolling()
        run = r
        partialText = nil
        if r.isTerminal {
            defaults.removeObject(forKey: lastRunKey)
            if r.status == "failed", let err = r.error, !items.contains(where: { if case .error = $0 { return true }; return false }) {
                items.append(.error(id: "e-run-\(r.id)", text: humanRunError(err)))
            } else if r.status == "expired" {
                items.append(.note(id: "n-exp-\(r.id)", kind: "warning", text: "That run expired before it finished."))
            }
            // Messages persisted server-side may differ from what we streamed;
            // reload quietly so history matches the dashboard.
            if let cid = conversation?.id, let page = try? await client.messages(conversationID: cid) {
                let persisted = page.messages.map { UAChatItem.message(id: $0.stableID, role: $0.role, text: $0.displayContent) }
                let extras = items.filter { if case .message = $0 { return false }; return true }
                items = persisted + extras.filter { if case .ask = $0 { return false }; return true }
                if let title = page.conversation?.title { conversation?.title = title }
            }
            finishIdle()
        } else {
            // Parked: waiting_confirmation → proposals already rendered; waiting_input →
            // the ask_user card is the prompt. Input stays enabled.
            if r.status == "waiting_confirmation" {
                if let resp = try? await client.proposals(runID: r.id) { for p in resp.proposals { upsertProposal(p) } }
            }
            isBusy = false
            statusText = friendlyStatus(r.status)
        }
    }

    private func finishIdle() {
        isBusy = false
        statusText = nil
        partialText = nil
        plan = []
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: Proposals

    private func upsertProposal(_ p: UAProposal) {
        if let idx = items.firstIndex(where: { $0.id == "p\(p.proposal_id)" }) {
            items[idx] = .proposal(p)
        } else {
            items.append(.proposal(p))
        }
        seenProposalIDs.insert(p.proposal_id)
    }

    private func refreshProposal(_ id: Int) {
        Task { [weak self] in
            guard let self = self else { return }
            if let fresh = try? await self.client.fetchProposal(id) { self.upsertProposal(fresh.proposal) }
        }
    }

    /// Confirm = fetch a FRESH nonce, then POST it. A stale nonce is retried once
    /// with a new one; any other failure is shown and the card re-enabled.
    func confirm(_ p: UAProposal) async {
        busyProposalIDs.insert(p.proposal_id)
        defer { busyProposalIDs.remove(p.proposal_id) }
        banner = nil
        do {
            let fresh = try await client.fetchProposal(p.proposal_id)
            upsertProposal(fresh.proposal)
            guard fresh.proposal.isPending, let nonce = fresh.confirm_nonce else {
                banner = "That action is no longer pending."
                return
            }
            let resp = try await client.confirm(proposalID: p.proposal_id, nonce: nonce)
            await handleProposalAction(resp, fallbackID: p.proposal_id)
        } catch {
            if case UnityWebSessionError.http(_, let body, _) = error, body?.error == "stale_confirmation" {
                banner = body?.message ?? "That confirmation expired — review and confirm again."
                refreshProposal(p.proposal_id)
                return
            }
            handle(error, context: "confirming that action")
            refreshProposal(p.proposal_id)
        }
    }

    func reject(_ p: UAProposal) async {
        busyProposalIDs.insert(p.proposal_id)
        defer { busyProposalIDs.remove(p.proposal_id) }
        do {
            let resp = try await client.reject(proposalID: p.proposal_id)
            await handleProposalAction(resp, fallbackID: p.proposal_id)
        } catch { handle(error, context: "declining that action"); refreshProposal(p.proposal_id) }
    }

    func undo(_ p: UAProposal) async {
        busyProposalIDs.insert(p.proposal_id)
        defer { busyProposalIDs.remove(p.proposal_id) }
        do {
            let resp = try await client.undo(proposalID: p.proposal_id)
            await handleProposalAction(resp, fallbackID: p.proposal_id)
        } catch { handle(error, context: "undoing that action"); refreshProposal(p.proposal_id) }
    }

    private func handleProposalAction(_ resp: UAProposalActionResponse, fallbackID: Int) async {
        if let p = resp.proposal { upsertProposal(p) } else { refreshProposal(fallbackID) }
        if let u = resp.undo { upsertProposal(u) }
        if (resp.run_resumed == true || resp.run_parked == true) {
            let rid = resp.run_id ?? run?.id
            if let rid = rid, let r = try? await client.run(rid) {
                await startRun(r)
            }
        }
    }

    // MARK: Helpers

    private func clearConnectivityFlags() {
        isOffline = false
        sessionLost = false
    }

    private func handle(_ error: Error, context: String, quiet: Bool = false) {
        if let e = error as? UnityWebSessionError {
            switch e {
            case .offline: isOffline = true
            case .notSignedIn, .sessionRejected: sessionLost = true
            default: break
            }
            if !quiet || banner == nil { banner = e.errorDescription }
        } else if !quiet {
            banner = "Something went wrong while \(context): \(error.localizedDescription)"
        }
    }

    func friendlyStatus(_ s: String) -> String {
        switch s {
        case "queued": return "Queued…"
        case "running": return "Thinking…"
        case "waiting_input": return "Unity asked you a question"
        case "waiting_confirmation": return "Waiting for your confirmation"
        case "waiting_external": return "Waiting on an external job…"
        case "succeeded": return "Done"
        case "failed": return "Failed"
        case "cancelled": return "Stopped"
        case "expired": return "Expired"
        default: return s.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    func humanTool(_ tool: String) -> String {
        tool.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: ".", with: " › ")
    }

    func humanRunError(_ err: String) -> String {
        switch err {
        case "budget_exhausted": return "Unity ran out of steps for this request. Try narrowing it down."
        case "anti_loop": return "Unity stopped because it was repeating itself. Try rephrasing."
        case "cancelled": return "Stopped."
        default: return err
        }
    }
}
