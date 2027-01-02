import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// Unity AI build 139 (2027-01-02) — the signed-in container: a native 3-tab
// TabView (Chats · Unity · Tasks). Unity (center) is the default tab and the
// visually prominent one. This file also owns the "briefing on app open"
// coordinator, which hooks into the same scenePhase path as build 138's
// lifecycle fixes (UnityAIStore.scenePhaseChanged stays the first call).

enum UnityTab: String, CaseIterable, Identifiable, Hashable {
    case chats, unity, tasks

    var id: String { rawValue }

    static let defaultTab: UnityTab = .unity

    var title: String {
        switch self {
        case .chats: return "Chats"
        case .unity: return "Unity"
        case .tasks: return "Tasks"
        }
    }

    var systemImage: String {
        switch self {
        case .chats: return "bubble.left.and.bubble.right"
        case .unity: return "sparkles"
        case .tasks: return "checklist"
        }
    }

    /// The center tab gets a larger, filled, always-accent symbol.
    var isProminent: Bool { self == .unity }
}

/// Tab selection + briefing coordinator. One instance per signed-in root.
@MainActor
final class UnityHomeModel: ObservableObject, UnityBriefingActions {
    @Published var selection: UnityTab = UnityTab.defaultTab
    /// "Settings" sheet (Unity access + Notifications & Mail; closed by push deep links).
    @Published var showSettings = false
    /// Build 140: a "Give access" flow is open.
    @Published private(set) var grantingAccess = false
    /// Build 140: last known Calendar access (briefing calendarStatus or a finished grant); nil = unknown.
    @Published var calendarAccessGranted: Bool?
    /// Build 140: Tasks tab model (open_task chips highlight a run there).
    weak var tasks: UnityTasksViewModel?
    /// Test seam: every force-refresh request made after access was granted.
    private(set) var forcedBriefingRequests = 0

    /// Debounce window for GET /ai/me/briefing (at most once per 10 min).
    static let briefingInterval: TimeInterval = 10 * 60

    let store: UnityAIStore
    private let briefingClient: UnityBriefingTransport
    private let now: () -> Date
    private(set) var lastBriefingCheck: Date?
    private(set) var briefingInFlight = false
    /// Briefing messages already presented (never re-yank the user to the same one).
    private(set) var presentedBriefingMessageIDs: Set<Int> = []
    /// Test/diagnostic counter: how many times a briefing was actually presented.
    private(set) var briefingPresentations = 0

    private let accessClient: UnityAccessTransport
    private let authenticator: UnityWebAuthenticating
    private let callbackScheme: String

    init(store: UnityAIStore, briefingClient: UnityBriefingTransport = UnityAIClient(), now: @escaping () -> Date = Date.init,
         accessClient: UnityAccessTransport = UnityAIClient(), authenticator: UnityWebAuthenticating = UnityWebAuthenticator(),
         callbackScheme: String = GoogleAuthConfig.reversedClientID) {
        self.store = store
        self.briefingClient = briefingClient
        self.now = now
        self.accessClient = accessClient
        self.authenticator = authenticator
        self.callbackScheme = callbackScheme
        store.briefingActions = self
    }

    /// Called on sign-in/boot and whenever the app becomes active. Never
    /// blocks the UI (callers run it in a Task); failures are logged only.
    /// force=true (right after Google access is granted) skips the 10-min
    /// debounce on both sides (GET /ai/me/briefing?force=1) and re-renders the
    /// briefing even if that message is already on screen (buttons change).
    func checkBriefing(reason: String, force: Bool = false) async {
        if store.isPreview { return }
        if force {
            // Right after access was granted: never drop the refresh because a
            // foreground check is mid-flight — wait for it (≤10 s), then go.
            var waited = 0
            while briefingInFlight && waited < 100 { try? await Task.sleep(nanoseconds: 100_000_000); waited += 1 }
        }
        if briefingInFlight { return }
        let t = now()
        if !force, let last = lastBriefingCheck, t.timeIntervalSince(last) < Self.briefingInterval { return }
        lastBriefingCheck = t
        briefingInFlight = true
        defer { briefingInFlight = false }
        if force { forcedBriefingRequests += 1 }
        let b: UABriefing
        do {
            b = try await briefingClient.briefing(force: force)
        } catch {
            DiagnosticLogger.shared.log("unity", "briefing (\(reason)) failed: \(error.localizedDescription)")
            return
        }
        if let s = b.normalizedCalendarStatus {
            if s == "ok" { calendarAccessGranted = true } else if s == "needs_access" { calendarAccessGranted = false }
        }
        guard !b.isEmpty, let cid = b.conversationId else { return }
        if !force, let mid = b.messageId {
            // One bubble per briefing: never re-present a message already shown
            // (this session, or the last one shown before a relaunch).
            if presentedBriefingMessageIDs.contains(mid) || store.lastShownBriefingMessageID == mid {
                // Don't navigate or re-post — but if that conversation is already on
                // screen (relaunch), quietly restore its buttons (e.g. Give access).
                if store.conversation?.id == cid && !store.isBusy { store.showBriefing(b) }
                return
            }
        }
        // Don't pull the user out of a live run or an unsettled send.
        if store.isBusy || store.pendingSend != nil {
            DiagnosticLogger.shared.log("unity", "briefing (\(reason)) skipped: run in progress")
            return
        }
        if let mid = b.messageId { presentedBriefingMessageIDs.insert(mid) }
        briefingPresentations += 1
        selection = .unity
        if store.conversation?.id != cid {
            await store.openConversation(id: cid)
        }
        store.showBriefing(b)
    }

    // MARK: Build 140 — Give access / Open task

    func grantAccess(_ option: UABriefingOption) async {
        _ = await grantAccess(scope: option.scope ?? "calendar", fromSettings: false)
    }

    /// Mint the one-time link, open Google's access page, and on ok=1 re-run the
    /// briefing with force=1. Returns true when access was granted. Errors show
    /// inline (briefing) or are returned for More → Unity to show.
    @discardableResult
    func grantAccess(scope: String, fromSettings: Bool) async -> Bool {
        guard !grantingAccess else { return false }
        grantingAccess = true
        defer { grantingAccess = false }
        store.clearInlineNote()
        do {
            let link = try await accessClient.googleAccessLink(scope: scope)
            guard let url = URL(string: link.url), url.scheme?.hasPrefix("http") == true else { throw UnityAccessError.badLink }
            let cb = try await authenticator.authenticate(url: url, callbackScheme: callbackScheme)
            guard let result = UnityAccessCallback(url: cb) else { throw UnityAccessError.badLink }
            guard result.ok else {
                lastAccessError = result.message
                if !fromSettings { store.showInlineNote(result.message) }
                return false
            }
            lastAccessError = nil
            if scope == "calendar" { calendarAccessGranted = true }
            store.removeGrantAccessOptions(scope: scope)
            if fromSettings { showSettings = false }
            await checkBriefing(reason: "access-granted", force: true)
            return true
        } catch UnityAccessError.cancelled {
            return false
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? "Couldn't open the Google access page. Try again in a moment."
            lastAccessError = msg
            if !fromSettings { store.showInlineNote(msg) }
            return false
        }
    }

    /// Last "Give access" failure in plain words (More → Unity shows it).
    @Published var lastAccessError: String?

    func openTask(_ option: UABriefingOption) {
        selection = .tasks
        tasks?.highlight(runID: option.runId, conversationID: option.conversationId, title: option.title)
    }

    /// Chats tab → open an existing conversation in the Unity tab.
    func openFromChats(_ c: UAConversation) async {
        selection = .unity
        await store.open(c)
    }

    func newChatFromChats() async {
        selection = .unity
        await store.newChat()
    }
}

// MARK: - Tab item label

struct UnityTabLabel: View {
    let tab: UnityTab

    var body: some View {
        if tab.isProminent {
            // Native tabItem only honors Image + Text; a pre-rendered, larger
            // symbol in the brand violet (alwaysOriginal) keeps the center tab
            // prominent whether or not it is selected.
            Image(uiImage: Self.prominentSymbol(tab.systemImage))
            Text(tab.title)
        } else {
            Label(tab.title, systemImage: tab.systemImage)
        }
    }

    static func prominentSymbol(_ name: String) -> UIImage {
        let config = UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold, scale: .large)
        let base = UIImage(systemName: name + ".fill", withConfiguration: config)
            ?? UIImage(systemName: name, withConfiguration: config)
            ?? UIImage()
        return base.withTintColor(UIColor(Theme.brandViolet), renderingMode: .alwaysOriginal)
    }
}

// MARK: - Chats tab

/// Unity conversation history (GET /ai/conversations) + New chat. The iOS app
/// has no staff-to-staff messaging, so "Chats" = your Unity conversations.
struct UnityChatsTab: View {
    @ObservedObject var home: UnityHomeModel
    @ObservedObject var store: UnityAIStore

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button {
                        Task { await home.newChatFromChats() }
                    } label: { Label("New chat", systemImage: "square.and.pencil") }
                    .accessibilityIdentifier("unity.chats.new")
                }
                Section("Recent") {
                    if store.conversations.isEmpty {
                        Text("No conversations yet. Start a new chat and it will show up here.")
                            .foregroundColor(.secondary)
                    }
                    ForEach(store.conversations) { c in
                        Button {
                            Task { await home.openFromChats(c) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.title?.isEmpty == false ? c.title! : "Untitled chat")
                                        .foregroundColor(.primary)
                                        .lineLimit(2)
                                    if let u = c.updated_at ?? c.created_at {
                                        Text(UnityDates.relative(u)).font(.caption).foregroundColor(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
                            }
                        }
                        .listRowBackground(store.conversation?.id == c.id ? Theme.primary.opacity(0.08) : nil)
                    }
                    .onDelete { idx in
                        let targets = idx.map { store.conversations[$0] }
                        Task { for c in targets { await store.delete(c) } }
                    }
                }
            }
            .navigationTitle("Chats")
            .refreshable { await store.refreshConversations() }
            .accessibilityIdentifier("unity.chats")
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - Briefing option buttons (button-only, same chip look as ask_user)

struct UnityOptionsView: View {
    let options: [UABriefingOption]
    let busy: Bool
    let onPick: (UABriefingOption) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options.filter { $0.optionKind != .unknown }) { o in
                    let prominent = o.optionKind == .grantAccess
                    Button { onPick(o) } label: {
                        HStack(spacing: 5) {
                            if o.optionKind == .grantAccess { Image(systemName: "calendar.badge.checkmark") }
                            if o.optionKind == .openTask { Image(systemName: "checklist") }
                            Text(o.displayLabel)
                        }
                    }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(prominent ? Theme.primary : Theme.primary.opacity(0.12))
                        .foregroundColor(prominent ? .white : Theme.primary)
                        .clipShape(Capsule())
                        .disabled(busy)
                        .accessibilityIdentifier(Self.accessibilityID(o))
                }
                if busy { ProgressView().scaleEffect(0.8) }
            }
        }
        .accessibilityIdentifier("unity.options")
    }

    static func accessibilityID(_ o: UABriefingOption) -> String {
        switch o.optionKind {
        case .grantAccess: return "unity.option.grant_access"
        case .openTask: return "unity.option.open_task.\(o.runId.map(String.init) ?? o.id)"
        default: return "unity.option.\(o.id)"
        }
    }
}
