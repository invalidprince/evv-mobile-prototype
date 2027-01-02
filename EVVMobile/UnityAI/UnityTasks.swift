import SwiftUI

// Unity AI build 139 (2027-01-02) — Tasks tab. Everything Unity is doing for
// you later, from routes that already exist (no new server routes):
//   • Scheduled / Recurring — agent schedules, GET /ai/schedules
//       pause  POST /ai/schedules/:id/pause · resume POST …/resume · cancel DELETE …/:id
//     (every cadence the server supports today repeats, so one-time
//      "Scheduled" rows only appear if the server adds a one-time kind)
//   • Waiting on replies — follow-up watches, GET /ai/me/followups
//       cancel POST /ai/me/followups/:id/cancel (active / due_notified only); no pause route → "—"
//   • Scheduled sends — no server route exists yet → shown as not available.

struct UnityTaskRow: Identifiable, Equatable {
    enum Kind: String { case scheduled, recurring, followup, scheduledSend, waiting }
    enum Action: String, CaseIterable { case pause, resume, cancel, open
        var title: String {
            switch self { case .pause: return "Pause"; case .resume: return "Resume"; case .cancel: return "Cancel"; case .open: return "Answer" }
        }
    }

    let id: String
    let kind: Kind
    let sourceID: Int
    let title: String
    let detail: String?
    /// Plain-language status ("Active", "Paused", "Waiting for a reply" …).
    let status: String
    /// Actions the server supports for this row; empty → the UI shows "—".
    let actions: [Action]
    /// Build 140: waiting runs open their conversation.
    var conversationID: Int? = nil
}

struct UnityTaskSection: Identifiable, Equatable {
    let kind: UnityTaskRow.Kind
    let title: String
    var rows: [UnityTaskRow]
    let emptyText: String
    /// Set when the list itself can't be loaded/isn't supported.
    var unavailableText: String?
    var id: String { kind.rawValue }
}

@MainActor
final class UnityTasksViewModel: ObservableObject {
    @Published private(set) var sections: [UnityTaskSection] = UnityTasksViewModel.map(schedules: [], followups: [])
    @Published private(set) var isLoading = false
    @Published private(set) var loadedOnce = false
    @Published var busyRowIDs: Set<String> = []
    @Published var errorText: String?

    /// Build 140: agent runs waiting on the user ("Waiting for your answer").
    @Published private(set) var waitingRows: [UnityTaskRow] = []
    /// Build 140: row highlighted by an open_task chip in the briefing.
    @Published private(set) var highlightedRowID: String?
    /// Build 141: "Unity did this" — automatic actions (pilot users; empty otherwise).
    @Published private(set) var didThis: [UAAgentAction] = []
    /// Set by the root view: "Answer" on a waiting run → its conversation in the Unity tab.
    var onOpenConversation: ((Int) -> Void)?

    private let client: UnityTasksTransport?

    /// client nil = DEBUG preview (canned rows, no network).
    init(client: UnityTasksTransport?) { self.client = client }

    var isEmpty: Bool { sections.allSatisfy { $0.rows.isEmpty } && waitingRows.isEmpty }

    // MARK: Build 140 — waiting runs + open_task highlight

    static func runTitle(_ r: UARun) -> String? {
        let plan = r.plan
        for key in ["title", "goal"] {
            if let s = plan?[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        }
        if let first = plan?["steps"]?.arrayValue?.first ?? plan?.arrayValue?.first {
            let s = (first["text"]?.stringValue ?? first["title"]?.stringValue ?? first.stringValue ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty { return s }
        }
        return nil
    }

    static func row(forRun r: UARun, title: String? = nil) -> UnityTaskRow {
        let t = title ?? runTitle(r) ?? "Task #\(r.id)"
        let status = r.status == "waiting_confirmation" ? "Needs your OK" : "Waiting for your answer"
        return UnityTaskRow(id: "r\(r.id)", kind: .waiting, sourceID: r.id, title: t, detail: nil,
                            status: status, actions: r.conversation_id == nil ? [] : [.open], conversationID: r.conversation_id)
    }

    /// open_task chip: highlight that run; if the list doesn't have it (yet), add it
    /// from what the chip carried so the user always lands on something.
    func highlight(runID: Int?, conversationID: Int?, title: String?) {
        guard let rid = runID else { highlightedRowID = nil; return }
        let id = "r\(rid)"
        if !waitingRows.contains(where: { $0.id == id }) {
            waitingRows.insert(UnityTaskRow(id: id, kind: .waiting, sourceID: rid,
                                            title: (title?.isEmpty == false ? title! : "Task #\(rid)"), detail: nil,
                                            status: "Waiting for your answer", actions: conversationID == nil ? [] : [.open],
                                            conversationID: conversationID), at: 0)
        }
        highlightedRowID = id
        Task { await self.refresh() }
    }

    // MARK: mapping (pure; unit-tested)

    static let sendsUnavailable = "Unity can't schedule an email to send later yet."

    static func map(schedules: [UASchedule]?, followups: [UAFollowup]?,
                    schedulesUnavailable: String? = nil, followupsUnavailable: String? = nil) -> [UnityTaskSection] {
        let visible = (schedules ?? []).filter { ($0.status ?? "active") != "cancelled" }
        let rows = visible.map(row(for:))
        let watching = (followups ?? []).filter { ["active", "due_notified"].contains($0.status) }
        return [
            UnityTaskSection(kind: .scheduled, title: "Scheduled", rows: rows.filter { $0.kind == .scheduled },
                             emptyText: "Nothing set to run once.", unavailableText: schedulesUnavailable),
            UnityTaskSection(kind: .recurring, title: "Recurring", rows: rows.filter { $0.kind == .recurring },
                             emptyText: "No repeating tasks. Ask Unity to do something every day or week and it shows up here.",
                             unavailableText: schedulesUnavailable),
            UnityTaskSection(kind: .followup, title: "Waiting on replies", rows: watching.map(row(for:)),
                             emptyText: "No emails waiting on a reply.", unavailableText: followupsUnavailable),
            UnityTaskSection(kind: .scheduledSend, title: "Scheduled sends", rows: [],
                             emptyText: sendsUnavailable, unavailableText: sendsUnavailable),
        ]
    }

    static func row(for s: UASchedule) -> UnityTaskRow {
        let title = (s.title?.isEmpty == false ? s.title : s.prompt) ?? "Untitled task"
        let status: String
        var actions: [UnityTaskRow.Action]
        switch s.status ?? "active" {
        case "paused":
            status = "Paused"; actions = [.resume, .cancel]
        case "cancelled":
            status = "Cancelled"; actions = []
        default:
            if s.running == true { status = "Running now" }
            else if let n = s.next_run_text, !n.isEmpty { status = "Next: \(n)" }
            else { status = "Active" }
            actions = [.pause, .cancel]
        }
        var detail = s.cadence_text
        if s.last_status == "failed" {
            detail = [detail, "Last run didn't finish"].compactMap { $0 }.joined(separator: " · ")
        }
        return UnityTaskRow(id: "s\(s.id)", kind: s.isOneTime ? .scheduled : .recurring, sourceID: s.id,
                            title: title, detail: detail, status: status, actions: actions)
    }

    static func row(for f: UAFollowup) -> UnityTaskRow {
        let who = (f.recipient_name?.isEmpty == false ? f.recipient_name : nil) ?? f.recipient_email
        let status: String
        switch f.status {
        case "due_notified": status = "No reply yet — reminder sent"
        case "active":
            if let d = f.due_at { status = "Waiting for a reply · check \(UnityDates.relative(d))" }
            else { status = "Waiting for a reply" }
        case "replied": status = "Replied"
        default: status = f.status.capitalized
        }
        let cancellable = ["active", "due_notified"].contains(f.status)
        return UnityTaskRow(id: "f\(f.id)", kind: .followup, sourceID: f.id,
                            title: f.subject.isEmpty ? "(no subject)" : f.subject, detail: "To \(who)",
                            status: status, actions: cancellable ? [.cancel] : [])
    }

    // MARK: loading / actions

    func refresh() async {
        guard let client = client else { return }
        isLoading = true
        defer { isLoading = false; loadedOnce = true }
        async let sched: Result<[UASchedule], Error> = Self.capture { try await client.schedules() }
        async let fups: Result<[UAFollowup], Error> = Self.capture { try await client.followups() }
        async let waiting: Result<[UARun], Error> = Self.capture { try await client.waitingRuns() }
        async let did: Result<[UAAgentAction], Error> = Self.capture { try await client.agentActions() }
        let (s, f, w, d) = await (sched, fups, waiting, did)
        if case .success(let rows) = d { didThis = rows }
        if case .success(let runs) = w {
            var rows = runs.map { Self.row(forRun: $0) }
            // Keep a highlighted chip row the server list doesn't (yet) include.
            if let h = highlightedRowID, !rows.contains(where: { $0.id == h }), let kept = waitingRows.first(where: { $0.id == h }) {
                rows.insert(kept, at: 0)
            }
            waitingRows = rows
        }
        var sUnavailable: String?, fUnavailable: String?
        var sv: [UASchedule]? = nil, fv: [UAFollowup]? = nil
        switch s { case .success(let v): sv = v; case .failure(let e): sUnavailable = Self.unavailableText(e, what: "scheduled tasks") }
        switch f { case .success(let v): fv = v; case .failure(let e): fUnavailable = Self.unavailableText(e, what: "email follow-ups") }
        sections = Self.map(schedules: sv, followups: fv, schedulesUnavailable: sUnavailable, followupsUnavailable: fUnavailable)
    }

    func perform(_ action: UnityTaskRow.Action, on row: UnityTaskRow) async {
        if action == .open, let cid = row.conversationID {
            if highlightedRowID == row.id { highlightedRowID = nil }
            onOpenConversation?(cid)
            return
        }
        guard let client = client, row.actions.contains(action) else { return }
        busyRowIDs.insert(row.id)
        defer { busyRowIDs.remove(row.id) }
        do {
            switch (row.kind, action) {
            case (.scheduled, .pause), (.recurring, .pause): try await client.pauseSchedule(row.sourceID)
            case (.scheduled, .resume), (.recurring, .resume): try await client.resumeSchedule(row.sourceID)
            case (.scheduled, .cancel), (.recurring, .cancel): try await client.cancelSchedule(row.sourceID)
            case (.followup, .cancel): try await client.cancelFollowup(row.sourceID)
            default: return
            }
            errorText = nil
        } catch {
            errorText = "Couldn't \(action.title.lowercased()) that: \(Self.plain(error))"
        }
        await refresh()
    }

    private static func capture<T>(_ op: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await op()) } catch { return .failure(error) }
    }

    static func unavailableText(_ e: Error, what: String) -> String {
        if case UnityWebSessionError.http(let code, _, _) = e {
            if code == 403 { return "Your account can't use \(what)." }
            if code == 404 || code == 503 { return "\(what.prefix(1).uppercased() + what.dropFirst()) aren't available right now." }
        }
        return "Couldn't load \(what). Pull down to try again."
    }

    static func plain(_ e: Error) -> String {
        if case UnityWebSessionError.http(_, let body, _) = e, let m = body?.message ?? body?.error { return m }
        return (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
    }

    #if DEBUG
    /// Canned rows for `-unityai-preview` (UI tests / screenshots).
    static func preview() -> UnityTasksViewModel {
        let m = UnityTasksViewModel(client: nil)
        m.sections = map(schedules: [
            UASchedule(id: 1, title: "Morning claims summary", cadence: .object(["kind": .string("weekdays")]),
                       cadence_text: "Weekdays at 8:00 AM", status: "active", next_run_text: "Mon, Jan 4, 8:00 AM ET"),
            UASchedule(id: 2, title: "Friday staffing check", cadence: .object(["kind": .string("weekly")]),
                       cadence_text: "Fridays at 3:00 PM", status: "paused"),
        ], followups: [
            UAFollowup(id: 5, recipient_email: "ellie@example.com", recipient_name: "Ellie", subject: "Scheduling our meeting",
                       status: "active", due_at: nil, sent_at: nil, replied_at: nil, conversation_id: nil),
        ])
        m.waitingRows = [row(forRun: UARun(id: 88, conversation_id: 1, status: "waiting_input",
                                           plan: .object(["title": .string("Schedule the SSB EHR meeting")]), error: nil,
                                           cancel_requested: nil, usage: nil, step_count: nil, write_count: nil,
                                           created_at: nil, finished_at: nil, mine: true))]
        m.loadedOnce = true
        return m
    }
    #endif
}

// MARK: - View

struct UnityTasksView: View {
    @ObservedObject var model: UnityTasksViewModel
    @State private var confirmCancel: UnityTaskRow?

    var body: some View {
        NavigationView {
          ScrollViewReader { proxy in
            List {
                if !model.waitingRows.isEmpty {
                    Section("Waiting for your answer") {
                        ForEach(model.waitingRows) { row in rowView(row) }
                    }
                }
                if !model.didThis.isEmpty {
                    Section("Unity did this") {
                        ForEach(model.didThis) { a in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(a.summary.isEmpty ? a.action_key : a.summary).font(.subheadline)
                                Text(a.statusText).font(.caption).foregroundColor(a.status == "done" ? Theme.success : .secondary)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("unity.tasks.didthis.\(a.id)")
                        }
                    }
                }
                if let err = model.errorText {
                    Section { Text(err).font(.footnote).foregroundColor(Theme.danger) }
                }
                if model.loadedOnce && model.isEmpty && model.sections.allSatisfy({ $0.unavailableText == nil || $0.kind == .scheduledSend }) {
                    Section {
                        VStack(spacing: 8) {
                            Image(systemName: "checklist").font(.largeTitle).foregroundColor(.secondary)
                            Text("Nothing waiting").font(.headline)
                            Text("When you ask Unity to do something later, repeat a task, or watch for an email reply, it will show up here.")
                                .font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .accessibilityIdentifier("unity.tasks.empty")
                    }
                }
                ForEach(model.sections) { section in
                    Section(section.title) {
                        if let u = section.unavailableText, section.rows.isEmpty {
                            HStack {
                                Text(u).font(.footnote).foregroundColor(.secondary)
                                Spacer()
                                Text("—").foregroundColor(.secondary).accessibilityLabel("No actions")
                            }
                        } else if section.rows.isEmpty {
                            Text(section.emptyText).font(.footnote).foregroundColor(.secondary)
                        } else {
                            ForEach(section.rows) { row in rowView(row) }
                        }
                    }
                }
            }
            .onChange(of: model.highlightedRowID) { id in
                guard let id = id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .top) }
            }
            .onAppear { if let id = model.highlightedRowID { proxy.scrollTo(id, anchor: .top) } }
            .navigationTitle("Tasks")
            .refreshable { await model.refresh() }
            .overlay { if model.isLoading && !model.loadedOnce { ProgressView() } }
            .task { if !model.loadedOnce { await model.refresh() } }
            .accessibilityIdentifier("unity.tasks")
            .alert("Cancel this?", isPresented: Binding(get: { confirmCancel != nil }, set: { if !$0 { confirmCancel = nil } })) {
                Button("Keep it", role: .cancel) { confirmCancel = nil }
                Button("Cancel it", role: .destructive) {
                    if let r = confirmCancel { Task { await model.perform(.cancel, on: r) } }
                    confirmCancel = nil
                }
            } message: {
                Text(confirmCancel?.kind == .followup ? "Unity will stop watching for a reply." : "Unity will stop running this task. You can't undo this.")
            }
          }
        }
        .navigationViewStyle(.stack)
    }

    @ViewBuilder private func rowView(_ row: UnityTaskRow) -> some View {
        let highlighted = model.highlightedRowID == row.id
        VStack(alignment: .leading, spacing: 6) {
            Text(row.title).font(.subheadline.weight(.semibold)).lineLimit(2)
            if let d = row.detail, !d.isEmpty { Text(d).font(.caption).foregroundColor(.secondary) }
            HStack(spacing: 8) {
                Text(row.status)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(statusColor(row).opacity(0.14))
                    .foregroundColor(statusColor(row))
                    .clipShape(Capsule())
                Spacer()
                if model.busyRowIDs.contains(row.id) {
                    ProgressView().scaleEffect(0.8)
                } else if row.actions.isEmpty {
                    Text("—").foregroundColor(.secondary).accessibilityLabel("No actions")
                } else {
                    ForEach(row.actions, id: \.self) { a in
                        Button(a.title) {
                            if a == .cancel { confirmCancel = row } else { Task { await model.perform(a, on: row) } }
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .tint(a == .cancel ? Theme.danger : Theme.primary)
                        .accessibilityIdentifier("unity.task.\(row.id).\(a.rawValue)")
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .id(row.id)
        .listRowBackground(highlighted ? Theme.primary.opacity(0.14) : nil)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(highlighted ? "unity.task.highlighted" : "unity.task.\(row.id)")
    }

    private func statusColor(_ row: UnityTaskRow) -> Color {
        if row.status == "Paused" { return Theme.warning }
        if row.status.hasPrefix("No reply") { return Theme.warning }
        return Theme.primary
    }
}
