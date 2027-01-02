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
final class UnityHomeModel: ObservableObject {
    @Published var selection: UnityTab = UnityTab.defaultTab
    /// "Notifications & Mail" sheet (closed by push deep links).
    @Published var showSettings = false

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

    init(store: UnityAIStore, briefingClient: UnityBriefingTransport = UnityAIClient(), now: @escaping () -> Date = Date.init) {
        self.store = store
        self.briefingClient = briefingClient
        self.now = now
    }

    /// Called on sign-in/boot and whenever the app becomes active. Never
    /// blocks the UI (callers run it in a Task); failures are logged only.
    func checkBriefing(reason: String) async {
        if store.isPreview { return }
        if briefingInFlight { return }
        let t = now()
        if let last = lastBriefingCheck, t.timeIntervalSince(last) < Self.briefingInterval { return }
        lastBriefingCheck = t
        briefingInFlight = true
        defer { briefingInFlight = false }
        let b: UABriefing
        do {
            b = try await briefingClient.briefing()
        } catch {
            DiagnosticLogger.shared.log("unity", "briefing (\(reason)) failed: \(error.localizedDescription)")
            return
        }
        guard !b.isEmpty, let cid = b.conversationId else { return }
        if let mid = b.messageId, presentedBriefingMessageIDs.contains(mid) { return }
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
                ForEach(options) { o in
                    Button(o.label) { onPick(o) }
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Theme.primary.opacity(0.12))
                        .foregroundColor(Theme.primary)
                        .clipShape(Capsule())
                        .disabled(busy)
                        .accessibilityIdentifier("unity.option.\(o.id)")
                }
                if busy { ProgressView().scaleEffect(0.8) }
            }
        }
        .accessibilityIdentifier("unity.options")
    }
}
