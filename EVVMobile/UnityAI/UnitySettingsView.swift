import SwiftUI

// UnitySettingsView.swift — build 46 (2027-01-01). "Notifications & Mail".
//
// Four per-user, server-side switches (evv-poc v0.4.901 /ai/me/unity-prefs):
//   • completion notifications (push when a run finishes after you left)
//   • urgent-email alerts (server checks YOUR inbox every N minutes, proposes a reply)
//   • follow-up watches (no reply to an email Unity sent → suggest a follow-up)
//   • writing-style learning (compact private profile from YOUR sent mail)
// Nothing here sends email. Every proposed reply/follow-up still needs the
// Confirm tap on an email.send card in the chat.

struct UnitySettingsView: View {
    @ObservedObject var store: UnityAIStore
    /// Build 140: owns the "Give access" flow (shared with the briefing button).
    @ObservedObject var home: UnityHomeModel
    @ObservedObject private var notif = UnityNotificationCenter.shared
    @Environment(\.dismiss) private var dismiss

    @State private var prefs: UAPrefs = .placeholder
    @State private var loaded = false
    @State private var busy = false
    @State private var error: String?
    @State private var toast: String?
    @State private var followups: [UAFollowup] = []
    @State private var quietEnabled = false
    /// Build 141: agent autonomy (pilot users only; nil until loaded or when not a pilot).
    @State private var agent: UAAgentSettings?

    private let client = UnityAIClient()
    private let intervals = [15, 30, 60, 120]
    private let followupChoices = [24, 48, 72, 168]

    var body: some View {
        NavigationView {
            List {
                unitySection
                notificationsSection
                inboxSection
                followupSection
                styleSection
                if let error = error {
                    Section { Text(error).font(.footnote).foregroundColor(.red) }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Done") { dismiss() } } }
            .overlay(alignment: .bottom) {
                if let toast = toast {
                    Text(toast).font(.footnote.bold()).padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color(.secondarySystemBackground), in: Capsule()).padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .task { await load() }
            .disabled(busy)
        }
        .navigationViewStyle(.stack)
    }

    // MARK: Sections

    /// Build 140: what Unity may use on your behalf. Plain wording — never "connect".
    private var calendarGranted: Bool {
        if loaded { return prefs.calendarAccessGranted || home.calendarAccessGranted == true }
        return home.calendarAccessGranted == true
    }

    private var unitySection: some View {
        Section {
            HStack {
                Label("Google Calendar access", systemImage: "calendar")
                Spacer()
                if calendarGranted {
                    Label("Granted", systemImage: "checkmark.circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline)
                        .foregroundColor(Theme.success)
                        .accessibilityIdentifier("unity.settings.calendar.granted")
                } else if home.grantingAccess {
                    ProgressView()
                } else {
                    Button("Give access") {
                        Task {
                            let ok = await home.grantAccess(scope: "calendar", fromSettings: true)
                            if ok { prefs.google_calendar = "granted"; prefs.google_calendar_access = "granted" } else if let e = home.lastAccessError { error = e }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.primary)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("unity.settings.calendar.give")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("unity.settings.calendar")
            if let a = agent, a.pilot {
                Toggle("Just do it", isOn: Binding(get: { a.isAuto }, set: { on in Task { await setAutonomy(on ? "auto" : "card") } }))
                    .accessibilityIdentifier("unity.settings.autonomy")
            }
        } header: { Text("Unity") } footer: {
            if let a = agent, a.pilot {
                Text(a.isAuto
                     ? "Unity acts first and then tells you what it did, with Undo where possible. It still asks you first for anything that mentions a client or health details, anyone outside fbhi.net, record changes, or after \(a.daily_cap ?? 20) automatic sends in a day."
                     : "Unity asks before it sends or changes anything. Turn on \"Just do it\" to let it handle follow-ups, replies and meeting times on its own and tell you afterward.")
            } else {
                Text(calendarGranted
                     ? "Unity can check when you're free and put meetings on your calendar after you confirm them."
                     : "Give Unity access to your Google Calendar so it can find times that work. Nothing is added to your calendar until you confirm it.")
            }
        }
    }

    /// Build 141: flip the autonomy switch (server owns the value; reload on failure).
    private func setAutonomy(_ mode: String) async {
        await run(nil) {
            let r = try await client.setAgentAutonomy(mode)
            agent?.autonomy = r.autonomy
            return mode == "auto" ? "Unity will act first and tell you." : "Unity will ask first."
        }
    }

    private var notificationsSection: some View {
        Section {
            Toggle("Notify me when a response is ready", isOn: binding(\.completion_push) { .init(completion_push: $0) })
            if notif.authorization == .denied {
                Button { notif.openSystemSettings() } label: {
                    Label("Notifications are off in iOS Settings — turn on", systemImage: "bell.slash")
                }.foregroundColor(.orange)
            } else if notif.authorization == .notDetermined {
                Button { notif.requestAuthorizationAndRegister() } label: { Label("Allow notifications", systemImage: "bell.badge") }
            }
            Button {
                Task { await run("Sending a test…") { _ = try await client.sendTestPush(); return "Test notification sent" } }
            } label: { Label("Send a test notification", systemImage: "paperplane") }
            .disabled(!loaded || (prefs.devices ?? 0) == 0)
        } header: { Text("Notifications") } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ask Unity something and close the app — the work keeps running on the server and you get a notification when the answer is ready. Tapping it opens that conversation.")
                if loaded && (prefs.devices ?? 0) == 0 { Text("This phone isn't registered for notifications yet. Allow notifications, then reopen this screen.") }
                if loaded && prefs.push_configured == false { Text("Push delivery is not configured on the server yet; settings are saved and take effect as soon as it is.") }
                Text("Notifications never include email contents or client information — just that something is ready to review.")
            }
        }
    }

    private var inboxSection: some View {
        Section {
            Toggle("Alert me about urgent or important email", isOn: binding(\.inbox_watch) { .init(inbox_watch: $0) })
            if prefs.inbox_watch {
                Picker("Check my inbox every", selection: Binding(get: { prefs.inbox_interval_min },
                                                                 set: { v in update(.init(inbox_interval_min: v)) })) {
                    ForEach(intervals, id: \.self) { Text($0 < 60 ? "\($0) min" : ($0 == 60 ? "1 hour" : "\($0 / 60) hours")).tag($0) }
                }
                Toggle("Quiet hours", isOn: Binding(get: { quietEnabled }, set: { on in
                    quietEnabled = on
                    update(on ? .init(quiet_start_hour: .some(prefs.quiet_start_hour ?? 21), quiet_end_hour: .some(prefs.quiet_end_hour ?? 7))
                              : .init(quiet_start_hour: .some(nil), quiet_end_hour: .some(nil)))
                }))
                if quietEnabled {
                    hourPicker("From", value: prefs.quiet_start_hour ?? 21) { update(.init(quiet_start_hour: .some($0))) }
                    hourPicker("Until", value: prefs.quiet_end_hour ?? 7) { update(.init(quiet_end_hour: .some($0))) }
                }
                if let t = prefs.inbox_checked_at, let d = UnitySettingsView.parse(t) {
                    HStack { Text("Last checked"); Spacer(); (Text(d, style: .relative) + Text(" ago")).foregroundColor(.secondary) }
                }
            }
        } header: { Text("Urgent email") } footer: {
            Text("Unity reads new mail in your own inbox on the server, flags anything alarming or that needs a reply, and opens a conversation with a proposed response. You review it there; nothing is sent, archived or marked until you tap Confirm. Only you can see these alerts.")
        }
    }

    private var followupSection: some View {
        Section {
            Toggle("Watch for replies to emails Unity sends", isOn: binding(\.followup_watch) { .init(followup_watch: $0) })
            if prefs.followup_watch {
                Picker("Suggest a follow-up after", selection: Binding(get: { prefs.followup_hours },
                                                                      set: { v in update(.init(followup_hours: v)) })) {
                    ForEach(followupChoices, id: \.self) { Text($0 < 48 ? "\($0) hours" : "\($0 / 24) days").tag($0) }
                }
                ForEach(followups.filter { $0.status == "active" || $0.status == "due_notified" }) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.subject).font(.subheadline).lineLimit(1)
                        Text("To \(f.recipient_name ?? f.recipient_email) · \(f.status == "active" ? "waiting for a reply" : "follow-up suggested")")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    .swipeActions { Button("Stop watching", role: .destructive) { Task { await cancel(f) } } }
                }
            }
        } header: { Text("Follow-ups") } footer: {
            Text("After you confirm an email, Unity watches that Gmail thread. If nobody replies by the deadline you get one notification with a suggested follow-up — it only goes out if you confirm it, and Unity never asks twice about the same email. Swipe a watch to stop it.")
        }
    }

    private var styleSection: some View {
        Section {
            Toggle("Learn my writing style", isOn: binding(\.style_learning) { .init(style_learning: $0) })
            if prefs.style_learning {
                if let n = prefs.style_sample_count, n > 0, let t = prefs.style_updated_at, let d = UnitySettingsView.parse(t) {
                    HStack { Text("Profile"); Spacer(); (Text("\(n) emails · ") + Text(d, style: .relative) + Text(" ago")).foregroundColor(.secondary) }
                    ForEach(prefs.style_summary ?? [], id: \.self) { line in
                        Text(line).font(.caption).foregroundColor(.secondary)
                    }
                } else {
                    Text("No profile yet — tap Refresh to build one.").font(.footnote).foregroundColor(.secondary)
                }
                Button {
                    Task { await run("Reading your sent mail…") { prefs = try await client.refreshStyle(); return "Writing style updated" } }
                } label: { Label("Refresh from my Sent mail", systemImage: "arrow.clockwise") }
            }
        } header: { Text("Writing style") } footer: {
            Text("Unity looks at a small sample of the emails you've sent and keeps only a short private profile — your usual greeting, sign-off, length and tone. The emails themselves are never stored, shared with other users, or used to train anything. Turning this off deletes the profile.")
        }
    }

    // MARK: Helpers

    private func hourPicker(_ label: String, value: Int, set: @escaping (Int) -> Void) -> some View {
        Picker(label, selection: Binding(get: { value }, set: set)) {
            ForEach(0..<24, id: \.self) { h in Text(UnitySettingsView.hourLabel(h)).tag(h) }
        }
    }

    static func hourLabel(_ h: Int) -> String {
        let f = DateFormatter(); f.dateFormat = "h a"
        return f.string(from: Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date())
    }

    static func parse(_ s: String) -> Date? {
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: s)
    }

    private func binding(_ key: WritableKeyPath<UAPrefs, Bool>, patch: @escaping (Bool) -> UnityAIClient.PrefsPatch) -> Binding<Bool> {
        Binding(get: { prefs[keyPath: key] }, set: { v in
            prefs[keyPath: key] = v
            update(patch(v))
        })
    }

    private func update(_ patch: UnityAIClient.PrefsPatch) {
        Task { await run(nil) { prefs = try await client.updatePrefs(patch); quietEnabled = prefs.quiet_start_hour != nil; return nil } }
    }

    private func load() async {
        notif.refreshAuthorization()
        if store.isPreview {
            // DEBUG preview (screenshots/UI tests): no network.
            var p = UAPrefs.placeholder
            p.google_calendar = ProcessInfo.processInfo.arguments.contains("-unityai-calendar-granted") ? "connected" : "reconnect"
            prefs = p
            loaded = true
            return
        }
        await run(nil) {
            prefs = try await client.prefs()
            quietEnabled = prefs.quiet_start_hour != nil
            loaded = true
            followups = (try? await client.followups()) ?? []
            agent = try? await client.agentSettings()   // Build 141: nil when the route is missing or not a pilot → switch hidden
            return nil
        }
    }

    private func cancel(_ f: UAFollowup) async {
        await run(nil) { try await client.cancelFollowup(f.id); followups = try await client.followups(); return "Stopped watching" }
    }

    private func run(_ progress: String?, _ body: () async throws -> String?) async {
        busy = true; error = nil
        if let p = progress { withAnimation { toast = p } }
        defer { busy = false }
        do {
            let done = try await body()
            withAnimation { toast = done }
            if done != nil { try? await Task.sleep(nanoseconds: 1_800_000_000); withAnimation { toast = nil } }
        } catch {
            withAnimation { toast = nil }
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
