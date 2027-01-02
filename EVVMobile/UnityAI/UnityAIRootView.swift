import SwiftUI

// Unity AI (2027-01-01) — the signed-in experience of the staging target: a
// full-screen chat with the Unity Assistant. Replaces MainTabView under the
// UNITY_AI compile flag (RootView.swift). Permission to use the agent, every
// tool call, and every write are decided server-side (canUseUnityAgent +
// the proposal/confirm gate) — the phone just renders what the server says.

struct UnityAIRootView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var store: UnityAIStore
    // Build 139: 3-tab container (Chats · Unity · Tasks) + briefing coordinator.
    @StateObject private var home: UnityHomeModel
    @StateObject private var tasks: UnityTasksViewModel

    init() {
        // TextEditor keeps an opaque UITextView background on iOS 15; clear it so the
        // composer placeholder and rounded card show through.
        UITextView.appearance().backgroundColor = .clear
        var s = UnityAIStore(scope: "")
        var t = UnityTasksViewModel(client: UnityAIClient())
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-unityai-preview") {
            s = UnityAIStore.preview()
            t = UnityTasksViewModel.preview()
        }
        #endif
        let h = UnityHomeModel(store: s)
        h.tasks = t
        t.onOpenConversation = { [weak s, weak h] cid in
            Task { @MainActor in
                h?.selection = .unity
                await s?.openConversation(id: cid)
            }
        }
        _store = StateObject(wrappedValue: s)
        _home = StateObject(wrappedValue: h)
        _tasks = StateObject(wrappedValue: t)
    }
    @State private var booted = false
    @ObservedObject private var notifications = UnityNotificationCenter.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $home.selection) {
            UnityChatsTab(home: home, store: store)
                .tabItem { UnityTabLabel(tab: .chats) }
                .tag(UnityTab.chats)
            UnityChatView(store: store, home: home)
                .tabItem { UnityTabLabel(tab: .unity) }
                .tag(UnityTab.unity)
            UnityTasksView(model: tasks)
                .tabItem { UnityTabLabel(tab: .tasks) }
                .tag(UnityTab.tasks)
        }
        .onChange(of: notifications.pendingDeepLink) { _ in Task { await consumeDeepLink() } }
        // Build 138: pause polling in the background, resume the SAME run on return (never an offline banner for suspension).
        // Build 139: after that, a debounced briefing check (non-blocking, silent on failure).
        .onChange(of: scenePhase) { phase in
            let active = phase == .active
            store.scenePhaseChanged(active: active)
            if active && booted { Task { await home.checkBriefing(reason: "foreground") } }
        }
        .task {
            guard !booted else { return }
            booted = true
            UnityNotificationCenter.shared.install()
            UnityNotificationCenter.shared.requestAuthorizationAndRegister()
            await store.boot()
            // Cold start from a tapped push: the link was parked before boot and wins over the briefing.
            let hadDeepLink = notifications.pendingDeepLink != nil
            await consumeDeepLink()
            if !hadDeepLink { await home.checkBriefing(reason: "sign-in") }
        }
    }

    /// Push tap → exact conversation (run pushes carry conversationId too).
    private func consumeDeepLink() async {
        guard booted, let link = notifications.pendingDeepLink else { return }
        notifications.pendingDeepLink = nil
        home.showSettings = false
        home.selection = .unity
        if let cid = link.conversationID {
            await store.openConversation(id: cid)
        } else if let rid = link.runID, let r = try? await UnityAIClient().run(rid), let cid = r.conversation_id {
            await store.openConversation(id: cid)
        }
    }
}

// MARK: - Unity tab (the assistant chat)

struct UnityChatView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var store: UnityAIStore
    @ObservedObject var home: UnityHomeModel
    @State private var draft = ""
    @State private var showSignOutConfirm = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        NavigationView {
            ZStack {
                Theme.screenBackground.ignoresSafeArea()
                VStack(spacing: 0) {
                    if let banner = store.banner {
                        UnityBannerView(text: banner, isOffline: store.isOffline, sessionLost: store.sessionLost,
                                        onRetry: { Task { await store.retryLast() } },
                                        onDismiss: { store.banner = nil },
                                        onSignOut: { showSignOutConfirm = true })
                    }
                    UnityTranscriptView(store: store, onChoice: { choice in Task { await store.send(choice) } })
                    UnityComposerView(draft: $draft, store: store, focused: $inputFocused,
                                      onSend: sendDraft, onStop: { Task { await store.stop() } })
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Unity AI").font(.headline)
                        if let t = store.conversation?.title, !t.isEmpty {
                            Text(t).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                    .accessibilityIdentifier("unity.title")
                }
                // Build 142: top-left is where iOS puts Back, and that is where the
                // compose button used to live — "going back" silently started an empty
                // chat (Nick, build 51). Now top-left really goes back (to Chats) and
                // compose lives top-right, the ONLY thing that starts a new chat.
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { home.selection = .chats } label: {
                        HStack(spacing: 3) { Image(systemName: "chevron.left"); Text("Chats") }
                    }
                    .accessibilityLabel("Chats")
                    .accessibilityIdentifier("unity.back.chats")
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { Task { await store.newChat() } } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("New chat")
                        .accessibilityIdentifier("unity.newchat")
                    Menu {
                        Button { home.selection = .chats } label: { Label("Past chats", systemImage: "bubble.left.and.bubble.right") }
                        Button { Task { await store.refreshConversations(); if let c = store.conversation { await store.open(c) } } } label: {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                        Button { home.showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                        Divider()
                        Text(appState.currentStaff.name)
                        Text(AppEnvironment.versionLabel)
                        Button(role: .destructive) { showSignOutConfirm = true } label: { Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .accessibilityIdentifier("unity.menu")
                }
            }
            .sheet(isPresented: $home.showSettings) {
                UnitySettingsView(store: store, home: home)
            }
            .alert("Sign out of Unity AI?", isPresented: $showSignOutConfirm) {
                Button("Cancel", role: .cancel) {}
                Button("Sign out", role: .destructive) {
                    store.stopPolling()
                    Task {
                        await PushRegistration.shared.unregisterUnityDevice()
                        await UnityWebSession.shared.reset()
                        appState.signOut()
                    }
                }
            } message: {
                Text("Your conversations stay on the server; you can sign back in with Google any time.")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func sendDraft() {
        let text = draft
        draft = ""
        Task { await store.send(text) }
    }
}

// MARK: - Banner

struct UnityBannerView: View {
    let text: String
    let isOffline: Bool
    let sessionLost: Bool
    let onRetry: () -> Void
    let onDismiss: () -> Void
    let onSignOut: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isOffline ? "wifi.slash" : (sessionLost ? "person.crop.circle.badge.exclamationmark" : "exclamationmark.triangle.fill"))
                .foregroundColor(isOffline ? .secondary : Theme.warning)
            Text(text).font(.footnote).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if sessionLost {
                Button("Sign out", action: onSignOut).font(.footnote.bold())
            } else if isOffline {
                Button("Retry", action: onRetry).font(.footnote.bold())
            }
            Button(action: onDismiss) { Image(systemName: "xmark").font(.caption) }
                .foregroundColor(.secondary)
        }
        .padding(10)
        .background(Theme.cardBackground)
        .accessibilityIdentifier("unity.banner")
    }
}

// MARK: - Transcript

struct UnityTranscriptView: View {
    @ObservedObject var store: UnityAIStore
    let onChoice: (String) -> Void
    /// "How I got this" sheet, hoisted out of the lazy cells.
    @State private var details: UnityDetailsPayload?

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Plain VStack (not Lazy): tall rich answers (tables + lists) made
                // LazyVStack re-measure forever while scrolling (CPU pegged, UI tests
                // never idle). Markdown parsing is cached, so eager layout stays cheap.
                VStack(alignment: .leading, spacing: 12) {
                    if store.items.isEmpty && !store.isLoadingHistory && store.partialText == nil {
                        UnityEmptyState(backTo: store.lastOpenedConversation) { c in Task { await store.open(c) } }
                    }
                    ForEach(store.items) { item in
                        UnityItemView(item: item, store: store, onChoice: onChoice,
                                      onDetails: { details = UnityDetailsPayload(text: $0) })
                            .id(item.id)
                    }
                    if let partial = store.partialText, !partial.isEmpty {
                        UnityBubble(role: "assistant") { UnityMarkdownView(text: UnityAnswerSplit.split(partial).answer) }
                            .opacity(0.85)
                            .id("partial")
                    }
                    if store.isBusy || store.statusText != nil {
                        UnityStatusPill(text: store.statusText ?? "Thinking…", plan: store.plan, busy: store.isBusy)
                            .id("status")
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
            }
            .onChange(of: store.items.count) { _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: store.partialText) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: store.statusText) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: store.isLoadingHistory) { loading in
                if !loading { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { proxy.scrollTo("bottom", anchor: .bottom) } }
            }
        }
        .accessibilityIdentifier("unity.transcript")
        .sheet(item: $details) { UnityDetailsSheet(details: $0.text) }
    }
}

struct UnityEmptyState: View {
    /// Build 142: an empty draft always offers the way back to the last real chat.
    var backTo: UAConversation? = nil
    var onBack: (UAConversation) -> Void = { _ in }
    var body: some View {
        VStack(spacing: 12) {
            Image("UnityMark")
                .resizable()
                .interpolation(.high)
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: Theme.brandViolet.opacity(0.3), radius: 14, x: 0, y: 6)
            Text("Ask Unity anything").font(.title3.bold())
            Text("Schedules, visits, claims, staff, reports — Unity reads the same data you can, thinks through the request, and asks before it changes anything.")
                .font(.footnote)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            if let c = backTo {
                Button { onBack(c) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward")
                        Text("Back to \(c.title?.isEmpty == false ? c.title! : "your last chat")").lineLimit(1)
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Theme.brandViolet.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
                .accessibilityIdentifier("unity.empty.back")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
        .accessibilityIdentifier("unity.empty")
    }
}

struct UnityItemView: View {
    let item: UAChatItem
    @ObservedObject var store: UnityAIStore
    let onChoice: (String) -> Void
    var onDetails: ((String) -> Void)? = nil

    var body: some View {
        switch item {
        case .message(_, let role, let text):
            if role == "user" {
                UnityBubble(role: role) {
                    UnityMarkdownView(text: text, foreground: .white)
                }
            } else {
                UnityAssistantMessageView(text: text, onDetails: onDetails)
            }
        case .partial(_, let text):
            UnityBubble(role: "assistant") { UnityMarkdownView(text: UnityAnswerSplit.split(text).answer) }
        case .note(_, let kind, let text):
            UnityNoteView(kind: kind, text: text)
        case .proposal(let p):
            UnityProposalCard(proposal: p, busy: store.busyProposalIDs.contains(p.proposal_id),
                              onConfirm: { Task { await store.confirm(p) } },
                              onReject: { Task { await store.reject(p) } },
                              onUndo: { Task { await store.undo(p) } })
        case .ask(_, let question, let choices):
            UnityAskView(question: question, choices: choices, onChoice: onChoice)
        case .options(let id, let options):
            UnityOptionsView(options: options, busy: store.busyOptionsItemID == id,
                             onPick: { o in Task { await store.chooseBriefingOption(o, itemID: id) } })
        case .error(_, let text):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.circle.fill").foregroundColor(Theme.danger)
                Text(text).font(.footnote).foregroundColor(Theme.danger).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Retry") { Task { await store.retryLast() } }.font(.footnote.bold())
            }
            .padding(10)
            .background(Theme.danger.opacity(0.08))
            .cornerRadius(10)
        }
    }
}

struct UnityBubble<Content: View>: View {
    let role: String
    @ViewBuilder let content: () -> Content

    var isUser: Bool { role == "user" }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isUser { Spacer(minLength: 40) }
            content()
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(isUser ? AnyView(Theme.brandGradient) : AnyView(Theme.cardBackground))
                .foregroundColor(isUser ? .white : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .textSelection(.enabled)
            if !isUser { Spacer(minLength: 40) }
        }
        .accessibilityIdentifier(isUser ? "unity.bubble.user" : "unity.bubble.assistant")
    }
}

struct UnityNoteView: View {
    let kind: String
    let text: String

    private var symbol: String {
        switch kind {
        case "action_executed": return "checkmark.seal.fill"
        case "action_failed": return "xmark.octagon.fill"
        case "rejection": return "hand.raised.fill"
        case "warning": return "exclamationmark.triangle.fill"
        case "external": return "clock.arrow.2.circlepath"
        case "cancel": return "stop.circle.fill"
        default: return "info.circle"
        }
    }
    private var tint: Color {
        switch kind {
        case "action_executed": return Theme.success
        case "action_failed": return Theme.danger
        case "warning": return Theme.warning
        default: return .secondary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundColor(tint)
            Text(text).font(.footnote).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, 6)
    }
}

struct UnityStatusPill: View {
    let text: String
    let plan: [UAPlanStep]
    let busy: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if busy { ProgressView().scaleEffect(0.8) }
                Text(text).font(.footnote).foregroundColor(.secondary)
            }
            if !plan.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(plan) { step in
                        HStack(spacing: 6) {
                            Image(systemName: step.status == "done" ? "checkmark.circle.fill" : (step.status == "active" || step.status == "in_progress" ? "circle.dotted" : "circle"))
                                .font(.caption)
                                .foregroundColor(step.status == "done" ? Theme.success : .secondary)
                            Text(step.text).font(.caption).foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.cardBackground.opacity(0.7))
        .cornerRadius(12)
        .accessibilityIdentifier("unity.status")
    }
}

struct UnityAskView: View {
    let question: String
    let choices: [String]
    let onChoice: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "questionmark.bubble.fill").foregroundColor(Theme.primary)
                Text("Unity needs an answer").font(.footnote.bold())
            }
            Text(question).font(.footnote)
            if !choices.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(choices, id: \.self) { c in
                            Button(c) { onChoice(c) }
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(Theme.primary.opacity(0.12))
                                .foregroundColor(Theme.primary)
                                .clipShape(Capsule())
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(Theme.cardBackground)
        .cornerRadius(12)
        .accessibilityIdentifier("unity.ask")
    }
}

// MARK: - Composer

struct UnityComposerView: View {
    @Binding var draft: String
    @ObservedObject var store: UnityAIStore
    var focused: FocusState<Bool>.Binding
    let onSend: () -> Void
    let onStop: () -> Void
    @State private var editorHeight: CGFloat = 40

    private var sendEnabled: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && store.canSend
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(alignment: .bottom, spacing: 10) {
                ZStack(alignment: .topLeading) {
                    // Invisible mirror of the draft drives the height (iOS 15 has no
                    // vertical-axis TextField), capped at ~5 lines.
                    Text(draft.isEmpty ? " " : draft)
                        .font(.body)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .opacity(0)
                        .background(GeometryReader { g in
                            Color.clear.preference(key: UnityEditorHeightKey.self, value: g.size.height)
                        })
                    if draft.isEmpty {
                        Text(placeholder).foregroundColor(.secondary).padding(.horizontal, 14).padding(.vertical, 10)
                    }
                    TextEditor(text: $draft)
                        .font(.body)
                        .focused(focused)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 2)
                        .unityClearEditorBackground()
                        .frame(height: min(max(editorHeight, 40), 130))
                        .accessibilityIdentifier("unity.input")
                }
                .onPreferenceChange(UnityEditorHeightKey.self) { editorHeight = $0 }
                .background(Theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                if store.isBusy {
                    Button(action: onStop) {
                        Image(systemName: "stop.fill")
                            .font(.headline)
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Theme.danger)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("Stop")
                    .accessibilityIdentifier("unity.stop")
                } else {
                    Button(action: onSend) {
                        Image(systemName: "arrow.up")
                            .font(.headline.bold())
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(sendEnabled ? AnyView(Theme.brandGradient) : AnyView(Color.gray.opacity(0.4)))
                            .clipShape(Circle())
                    }
                    .disabled(!sendEnabled)
                    .accessibilityLabel("Send")
                    .accessibilityIdentifier("unity.send")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.screenBackground)
        }
    }

    private var placeholder: String {
        switch store.run?.status {
        case "waiting_confirmation": return "Reply “yes” / “no”, or tap a card above"
        case "waiting_input": return "Answer Unity…"
        default: return "Message Unity…"
        }
    }
}

// MARK: - Conversations

struct UnityConversationsSheet: View {
    @ObservedObject var store: UnityAIStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section("Recent") {
                    if store.conversations.isEmpty {
                        Text("No conversations yet").foregroundColor(.secondary)
                    }
                    ForEach(store.conversations) { c in
                        Button {
                            dismiss()
                            Task { await store.open(c) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.title?.isEmpty == false ? c.title! : "Untitled chat")
                                    .foregroundColor(.primary)
                                    .lineLimit(2)
                                if let u = c.updated_at ?? c.created_at {
                                    Text(UnityDates.relative(u)).font(.caption).foregroundColor(.secondary)
                                }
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
            .navigationTitle("Conversations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("Done") { dismiss() } }
            }
            .refreshable { await store.refreshConversations() }
        }
        .navigationViewStyle(.stack)
    }
}

extension View {
    /// iOS 16+ TextEditor ignores UIAppearance; hide its scroll background so the
    /// composer card and placeholder show through (no-op on iOS 15).
    @ViewBuilder func unityClearEditorBackground() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollContentBackground(.hidden).background(Color.clear)
        } else {
            self.background(Color.clear)
        }
    }
}

struct UnityEditorHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 40
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

enum UnityDates {
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let isoPlain: ISO8601DateFormatter = ISO8601DateFormatter()
    static let sql: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func parse(_ s: String) -> Date? {
        iso.date(from: s) ?? isoPlain.date(from: s) ?? sql.date(from: s)
    }

    static func relative(_ s: String) -> String {
        guard let d = parse(s) else { return s }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }
}

