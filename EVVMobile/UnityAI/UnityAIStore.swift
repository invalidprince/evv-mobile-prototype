import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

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
    /// Build 139: server-defined option buttons under a briefing message
    /// (button-only; a tap posts the option id, never free text).
    case options(id: String, options: [UABriefingOption])

    var id: String {
        switch self {
        case .message(let id, _, _), .partial(let id, _), .note(let id, _, _), .ask(let id, _, _), .error(let id, _),
             .options(let id, _): return id
        case .proposal(let p): return "p\(p.proposal_id)"
        }
    }
}

/// Build 140: briefing buttons the phone handles itself (no POST /ai/me/briefing/option).
@MainActor
protocol UnityBriefingActions: AnyObject {
    /// "Give access" → one-time Google access page → re-run the briefing.
    func grantAccess(_ option: UABriefingOption) async
    /// "Open task" → Tasks tab, that run highlighted.
    func openTask(_ option: UABriefingOption)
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
    /// Build 139: an option-button row whose POST is in flight (disables it).
    @Published var busyOptionsItemID: String?
    /// Build 140: set by UnityHomeModel (grant_access / open_task taps).
    weak var briefingActions: UnityBriefingActions?

    var lastUserMessage: String?
    /// DEBUG-only canned transcript (UI tests / screenshots); never talks to the server.
    private(set) var isPreview = false
    private(set) var pollTask: Task<Void, Never>?
    private var lastSeq = 0
    private var seenProposalIDs: Set<Int> = []
    private let client: UnityAITransport
    private let briefingClient: UnityBriefingTransport
    private let defaults: UserDefaults
    private let scopeKey: String

    // Build 138 — app lifecycle. iOS suspends the process (and kills its sockets)
    // when the user switches apps; that is NOT "offline". Live run 21 (2027-01-01
    // 16:00): POST /ai/chat was accepted and the run went to waiting_input
    // server-side, but the client saw the dropped socket, removed the bubble and
    // showed "You appear to be offline". Rules now:
    //   • the server owns the run; backgrounding never cancels/fails it
    //   • polling pauses while inactive (no banner), resumes the SAME run on return
    //   • a transport failure on send is reconciled against GET /ai/runs before
    //     it is ever called a failure — never a duplicate submission
    private(set) var appActive = true
    private(set) var pausedRunID: Int?
    /// A send whose socket died while the app was inactive; settled on foreground.
    private(set) var pendingSend: (text: String, conversationID: Int?)?

    init(client: UnityAITransport = UnityAIClient(), defaults: UserDefaults = .standard, scope: String = "",
         briefing: UnityBriefingTransport = UnityAIClient()) {
        self.client = client
        self.briefingClient = briefing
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
        if ProcessInfo.processInfo.arguments.contains("-unityai-briefing") { s.loadBriefingPreview() }
        return s
    }

    /// Build 140 screenshots/UI test: the exact v0.4.906 live briefing (legacy
    /// needs_connect wording, no button) → rewritten text + "Give access" + "Open task".
    func loadBriefingPreview() {
        run = nil
        statusText = nil
        isBusy = false
        conversation = UAConversation(id: 173, title: "Your briefing", created_at: nil, updated_at: nil)
        conversations = [conversation!]
        let legacy = "Ellie replied and can't do Thursday, Jan 7 or Friday, Jan 8 morning. Connect Google Calendar in Settings → Unity to let me suggest times.\n\nTask “Schedule the SSB EHR meeting” is waiting for your answer."
        items = [.message(id: "m458", role: "assistant", text: legacy)]
        showBriefing(UABriefing(conversationId: 173, messageId: 458, text: legacy,
                                options: [UABriefingOption(id: "", label: "Open task", kind: "open_task", runId: 88,
                                                           conversationId: 1, title: "Schedule the SSB EHR meeting")],
                                calendarStatus: "needs_connect"))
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
            // Build 140: v0.4.906 briefings in the history said "Connect Google Calendar in Settings → Unity";
            // show the plain access request instead (Calendar sentences only).
            items = page.messages.map { m in
                .message(id: m.stableID, role: m.role,
                         text: m.role == "assistant" ? UABriefing.rewriteLegacyAccessWording(m.displayContent) : m.displayContent)
            }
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

    /// Compose → a LOCAL draft. Build 142: no server conversation is created until
    /// the first message is sent (send() with a nil conversation makes the server
    /// create one), so an accidental tap never buries the last real chat behind an
    /// empty, untitled one and never overwrites the remembered last conversation.
    /// That accidental tap is exactly what Nick hit on build 51 ("I went into a chat
    /// and then I went back and there's nothing in there"): the compose button sat
    /// top-left where iOS puts Back, so going "back" created an empty chat.
    func newChat() async {
        stopPolling()
        conversation = nil
        items = []
        run = nil
        banner = nil
        statusText = nil
        isBusy = false
    }

    /// The chat to go back to from an empty draft: the remembered last conversation
    /// (or the most recent one), if any exists.
    var lastOpenedConversation: UAConversation? {
        if conversation != nil { return nil }
        if let saved = defaults.object(forKey: lastConversationKey) as? Int, let c = conversations.first(where: { $0.id == saved }) { return c }
        return conversations.first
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
        let convAtSend = conversation?.id
        let bg = beginBackgroundWork("unity.send")
        defer { endBackgroundWork(bg) }
        do {
            let (status, body) = try await client.sendChat(conversationID: convAtSend, message: text)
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
            if case UnityWebSessionError.http(409, let body, _) = error, let rid = body?.run_id {
                // The server says a run is still active — attach to it instead of failing.
                if let r = try? await client.run(rid) { await startRun(r) } else { finishIdle() }
                return
            }
            if case UnityWebSessionError.offline = error {
                // The socket died mid-request (typical when the app is backgrounded).
                // The server may well have accepted the message — look before failing.
                switch await reconcileSend(text: text, conversationID: convAtSend) {
                case .found:
                    return
                case .unreachable where !appActive:
                    // Expected suspension, not an outage: keep the bubble, settle on foreground.
                    pendingSend = (text, convAtSend)
                    statusText = "Waiting to reconnect…"
                    return
                case .unreachable, .notFound:
                    break
                }
            }
            failSend(text: text, error: error)
        }
    }

    /// Honest failure: the message is not on the server. Remove the optimistic
    /// bubble and offer Retry (which reconciles again before re-sending).
    private func failSend(text: String, error: Error) {
        removeOptimisticBubble(text)
        finishIdle()
        handle(error, context: "sending your message")
        items.append(.error(id: "e-\(UUID().uuidString)", text: banner ?? "Couldn't send that."))
    }

    private func removeOptimisticBubble(_ text: String) {
        items.removeAll { if case .message(_, let role, let t) = $0 { return role == "user" && t == text && $0.id.hasPrefix("u-") } ; return false }
    }

    enum ReconcileResult { case found, notFound, unreachable }

    /// Did the server accept `text` even though our request failed? Checks the
    /// run list for a recent run in this conversation (or, for a brand-new chat,
    /// in a conversation we did not know about) whose persisted last user message
    /// is exactly this text. Found → adopt that run (resume or show its result)
    /// instead of re-sending. This is what makes Retry safe from duplicates.
    func reconcileSend(text: String, conversationID: Int?) async -> ReconcileResult {
        guard let runs = try? await client.runs() else { return .unreachable }
        let known = Set(conversations.map { $0.id })
        let candidates = runs
            .filter { r in
                guard let cid = r.conversation_id else { return false }
                if let want = conversationID { return cid == want }
                return !known.contains(cid)
            }
            .filter { Self.isRecent($0.created_at, within: 15 * 60) }
            .sorted { $0.id > $1.id }
        for r in candidates.prefix(3) {
            guard let cid = r.conversation_id, let page = try? await client.messages(conversationID: cid) else { continue }
            guard let lastUser = page.messages.last(where: { $0.role == "user" }),
                  lastUser.content.trimmingCharacters(in: .whitespacesAndNewlines) == text else { continue }
            if conversation?.id != cid {
                conversation = UAConversation(id: cid, title: page.conversation?.title, created_at: nil, updated_at: nil)
                defaults.set(cid, forKey: lastConversationKey)
                await refreshConversations()
            } else if let title = page.conversation?.title { conversation?.title = title }
            let persisted = page.messages.map { UAChatItem.message(id: $0.stableID, role: $0.role, text: $0.displayContent) }
            let extras = items.filter { if case .message = $0 { return false }; if case .error = $0 { return false }; return true }
            items = persisted + extras
            clearConnectivityFlags()
            banner = nil
            if r.pollingShouldStop { run = r; lastSeq = 0; await finishRun(r) } else { await startRun(r) }
            return .found
        }
        return .notFound
    }

    static func isRecent(_ iso: String?, within seconds: TimeInterval, now: Date = Date()) -> Bool {
        guard let iso = iso else { return true } // cannot tell — the message-text check decides
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let d = f.date(from: iso) ?? { f.formatOptions = [.withInternetDateTime]; return f.date(from: iso) }()
        guard let date = d else { return true }
        return now.timeIntervalSince(date) < seconds
    }

    func retryLast() async {
        guard let m = lastUserMessage else { return }
        items.removeAll { if case .error = $0 { return true }; return false }
        // The failed attempt may have landed after all (socket died after the
        // server read the body). Attach to it rather than sending twice.
        if await reconcileSend(text: m, conversationID: conversation?.id) == .found { return }
        await send(m)
    }

    // MARK: App lifecycle (scenePhase)

    /// Called from the root view's scenePhase. Background: pause polling, keep the
    /// run. Foreground: settle any in-flight send, then resume the same run.
    func scenePhaseChanged(active: Bool) {
        if isPreview { return }
        let was = appActive
        appActive = active
        if !active {
            if let r = run, !r.isTerminal, pollTask != nil {
                pausedRunID = r.id
                stopPolling()
            }
            return
        }
        if was { return }
        Task { [weak self] in await self?.resumeAfterForeground() }
    }

    func resumeAfterForeground() async {
        if let p = pendingSend {
            pendingSend = nil
            switch await reconcileSend(text: p.text, conversationID: p.conversationID) {
            case .found: return
            case .notFound:
                failSend(text: p.text, error: UnityWebSessionError.handoffFailed("That message didn't reach Unity."))
                banner = "That message didn't reach Unity. Tap Retry to send it again."
                return
            case .unreachable:
                failSend(text: p.text, error: UnityWebSessionError.offline(URLError(.notConnectedToInternet)))
                return
            }
        }
        if let id = pausedRunID {
            pausedRunID = nil
            if run?.id == id, pollTask == nil {
                isBusy = true
                pollTask = Task { [weak self] in await self?.pollLoop(runID: id) }
            }
        }
    }

    private func beginBackgroundWork(_ name: String) -> Any? {
        #if canImport(UIKit) && !os(watchOS)
        if isPreview { return nil }
        var id = UIBackgroundTaskIdentifier.invalid
        id = UIApplication.shared.beginBackgroundTask(withName: name) {
            UIApplication.shared.endBackgroundTask(id)
        }
        return id == .invalid ? nil : id
        #else
        return nil
        #endif
    }

    private func endBackgroundWork(_ token: Any?) {
        #if canImport(UIKit) && !os(watchOS)
        if let id = token as? UIBackgroundTaskIdentifier { UIApplication.shared.endBackgroundTask(id) }
        #endif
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
                if !appActive {
                    // Suspended, not offline: park the loop; foreground resumes it.
                    pausedRunID = runID
                    pollTask = nil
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

    // MARK: Briefing (build 139)

    /// Show a briefing in the (already opened) conversation: make sure the
    /// assistant message is on screen, then its option buttons under it.
    ///
    /// Build 140 — ONE bubble per briefing: an item id already on screen is never
    /// appended again (its text is refreshed in place), older briefings' buttons
    /// are replaced by the new set, legacy "connect … Settings → Unity" wording is
    /// rewritten to the plain access request, unknown option kinds are dropped.
    func showBriefing(_ b: UABriefing) {
        guard !b.isEmpty else { return }
        let text = b.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawText = (b.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let msgItemID = b.messageId.map { "m\($0)" }
        // Old briefing bubbles in the history (v0.4.906) may still say "Connect … Settings → Unity".
        items = items.map { item in
            if case .message(let id, "assistant", let t) = item {
                let fixed = UABriefing.rewriteLegacyAccessWording(t)
                if fixed != t { return .message(id: id, role: "assistant", text: fixed) }
            }
            return item
        }
        if let mid = msgItemID, let idx = items.firstIndex(where: { $0.id == mid }) {
            if !text.isEmpty { items[idx] = .message(id: mid, role: "assistant", text: text) }
        } else {
            let sameText = items.contains { item in
                if case .message(_, "assistant", let t) = item, !text.isEmpty {
                    let tt = t.trimmingCharacters(in: .whitespacesAndNewlines)
                    return tt == text || (!rawText.isEmpty && tt == rawText)
                }
                return false
            }
            if !sameText && !text.isEmpty {
                items.append(.message(id: msgItemID ?? "briefing-\(text.hashValue)", role: "assistant", text: text))
            }
        }
        // One live set of briefing buttons: drop every earlier briefing's row.
        items.removeAll { if case .options(let id, _) = $0 { return id.hasPrefix("bo") }; return false }
        let opts = b.displayOptions
        if !opts.isEmpty {
            items.append(.options(id: "bo\(b.messageId ?? b.conversationId ?? 0)", options: opts))
        }
        if let mid = b.messageId { lastShownBriefingMessageID = mid }
    }

    // MARK: Build 140 — persisted "last briefing shown" (survives relaunch)

    private var lastBriefingKey: String { scopeKey + ".lastBriefingMessage" }
    var lastShownBriefingMessageID: Int? {
        get { defaults.object(forKey: lastBriefingKey) as? Int }
        set { defaults.set(newValue, forKey: lastBriefingKey) }
    }

    /// Inline, non-retry note under the transcript (e.g. Google access didn't go through).
    func showInlineNote(_ text: String, kind: String = "warning") {
        items.removeAll { $0.id == "access-note" }
        items.append(.note(id: "access-note", kind: kind, text: text))
    }

    func clearInlineNote() { items.removeAll { $0.id == "access-note" } }

    /// After access is granted the old "Give access" button must go, even if the
    /// forced briefing comes back empty.
    func removeGrantAccessOptions(scope: String) {
        items = items.compactMap { item in
            guard case .options(let id, let opts) = item else { return item }
            let kept = opts.filter { !($0.optionKind == .grantAccess && ($0.scope ?? "calendar") == scope) }
            if kept.isEmpty { return nil }
            return kept.count == opts.count ? item : .options(id: id, options: kept)
        }
    }

    /// Option tap → POST /ai/me/briefing/option. The result is an ordinary
    /// proposal card (UnityProposalCard confirm flow) and/or a run to follow.
    /// Build 140: grant_access / open_task are handled on the phone (no POST);
    /// unknown kinds do nothing.
    func chooseBriefingOption(_ option: UABriefingOption, itemID: String) async {
        switch option.optionKind {
        case .grantAccess:
            await briefingActions?.grantAccess(option)
            return
        case .openTask:
            briefingActions?.openTask(option)
            return
        case .unknown:
            return
        case .slot:
            break
        }
        guard busyOptionsItemID == nil else { return }
        busyOptionsItemID = itemID
        defer { busyOptionsItemID = nil }
        do {
            let resp = try await briefingClient.chooseBriefingOption(option.id)
            items.removeAll { $0.id == itemID }
            items.append(.message(id: "bu-\(itemID)-\(option.id)", role: "user", text: option.label))
            if let m = resp.message, m.role == "assistant" {
                items.append(.message(id: m.stableID, role: m.role, text: m.displayContent))
            }
            for p in resp.allProposals { upsertProposal(p) }
            clearConnectivityFlags()
            if let r = resp.run, !r.isTerminal {
                await startRun(r)
            } else if let rid = resp.run_id ?? resp.allProposals.first?.run_id,
                      let r = try? await client.run(rid), !r.isTerminal {
                await startRun(r)
            }
        } catch {
            handle(error, context: "sending that choice")
        }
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
