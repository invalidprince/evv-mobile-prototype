import SwiftUI

struct MoreView: View {
    @EnvironmentObject var appState: AppState
    @State private var visitReminders = true
    @State private var openShiftAlerts = true
    @State private var docReminders = true
    @State private var biometric = true
    @State private var language = "English"
    @State private var isSubmittingLog = false
    @State private var showLogSuccess = false
    @State private var showLogError = false
    /// Cookbook (2026-12-25) — non-nil only when GET /me/cookbook/status
    /// says the feature is on for THIS account (server-gated; 403/404 or an
    /// older server keeps the row hidden). Memory-only.
    @State private var cookbookStatus: CookbookStatus?

    var body: some View {
        NavigationView {
            List {
                // Profile
                Section {
                    HStack(spacing: 14) {
                        AvatarView(name: appState.currentStaff.name, size: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(appState.currentStaff.name)
                                .font(.headline)
                            Text(appState.currentStaff.role)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            if let staff = appState.serverStaff {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.caption2)
                                    Text(staff.email)
                                }
                                .font(.caption)
                                .foregroundColor(Theme.success)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                // Cookbook — Recipe Inbox + Master Cookbook (2026-12-25). A
                // pushed screen, not a tab: the 5-tab cap is full.
                if let cb = cookbookStatus {
                    Section(header: Text("Personal")) {
                        NavigationLink(destination: CookbookView(initialStatus: cb)) {
                            HStack {
                                Label("Cookbook", systemImage: "book.fill")
                                Spacer()
                                if let n = cb.recipeCount {
                                    Text("\(n)").foregroundColor(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("more.cookbook")
                    }
                }

                // My Documents moved to the Work tab (build 29, per Nick
                // 2026-08-26 — "Taking out the doc uploads from more").
                // MyDocumentsView itself is unchanged; only the entry point
                // moved. Mock mode keeps the demo credentials list below.

                // Credentials (mock demo data only)
                if appState.mode == .mock {
                Section(header: Text("Credentials")) {
                    ForEach(MockData.credentials) { cred in
                        HStack {
                            credIcon(cred.status)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cred.name).font(.subheadline)
                                Text(cred.detail)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                }

                // Sync Status (passive — auto-sync handles everything)
                Section(header: Text("Sync Status"),
                        footer: Text("Data syncs automatically when you're online. Items created offline will sync as soon as connectivity is restored.")) {
                    // Connection status
                    HStack {
                        Label("Connection", systemImage: appState.effectivelyOnline ? "wifi" : "wifi.slash")
                        Spacer()
                        Text(appState.effectivelyOnline ? "Online" : "Offline")
                            .foregroundColor(appState.effectivelyOnline ? Theme.success : Theme.danger)
                            .font(.subheadline.weight(.medium))
                    }
                    // Pending items
                    HStack {
                        Label("Pending items", systemImage: "tray.full")
                        Spacer()
                        Text("\(appState.pendingSyncCount)")
                            .foregroundColor(appState.pendingSyncCount > 0 ? Theme.warning : Theme.success)
                            .font(.headline)
                    }
                    // Last sync
                    HStack {
                        Label("Last sync", systemImage: "clock")
                        Spacer()
                        Text(appState.lastSyncRelativeText)
                            .foregroundColor(.secondary)
                    }
                    // Sync status / manual fallback
                    if appState.isSyncing {
                        HStack {
                            ProgressView().scaleEffect(0.8)
                            Text("Syncing…")
                        }
                    } else if appState.pendingSyncCount > 0 && appState.effectivelyOnline {
                        Button(action: { appState.syncNow() }) {
                            Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                }

                // Notifications
                Section(header: Text("Notifications")) {
                    Toggle("Visit reminders", isOn: $visitReminders)
                    Toggle("Open shift alerts", isOn: $openShiftAlerts)
                    Toggle("Documentation reminders", isOn: $docReminders)
                }

                // Settings
                Section(header: Text("Settings")) {
                    Toggle("Face ID / Touch ID sign-in", isOn: $biometric)
                    Picker("Language", selection: $language) {
                        Text("English").tag("English")
                        Text("Español").tag("Español")
                    }
                }

                // Server mode controls
                if appState.mode == .server {
                    Section(header: Text("Server"),
                            footer: Text("Offline queue: \(appState.offlineQueue.count) action(s) pending.")) {
                        Button(action: {
                            Task { await appState.refreshServerShifts() }
                        }) {
                            Label("Refresh Shifts", systemImage: "arrow.clockwise")
                        }
                    }
                }

                // Demo controls (only in mock mode)
                if appState.mode == .mock {
                    Section(header: Text("Demo"), footer: Text("GPS: when on, the next clock-in can’t capture GPS and asks for a manually entered service address, flagging the visit for manager review.\n\nOffline: simulates loss of connectivity. Pending items queue up and auto-sync when toggled back off.")) {
                        Toggle("Simulate GPS unavailable", isOn: $appState.simulateGPSUnavailable)
                        Toggle("Simulate offline", isOn: $appState.simulateOffline)
                    }

                    Section(header: Text("Demo — Note Reminders"),
                            footer: Text("Notes are due the same day as the visit. In real use, a reminder fires at 7:00 PM if a note is still open, and again at midnight when it becomes late. These buttons fire the same notifications instantly.")) {
                        Button(action: { appState.sendTestNoteReminder(late: false) }) {
                            Label("Send end-of-day reminder now", systemImage: "bell.badge")
                        }
                        Button(action: { appState.sendTestNoteReminder(late: true) }) {
                            Label("Send \"note is late\" alert now", systemImage: "bell.badge.waveform")
                                .foregroundColor(Theme.danger)
                        }
                    }
                }

                // F3: Diagnostic log submission
                Section(header: Text("Diagnostics"),
                        footer: Text("Send recent app events (API errors, sync, offline activity) to help diagnose issues. \(DiagnosticLogger.shared.entryCount) event(s) buffered.")) {
                    Button(action: submitLog) {
                        if isSubmittingLog {
                            HStack(spacing: 8) {
                                ProgressView().scaleEffect(0.8)
                                Text("Submitting…")
                            }
                        } else {
                            Label("Submit Diagnostic Log", systemImage: "ladybug")
                        }
                    }
                    .disabled(isSubmittingLog || DiagnosticLogger.shared.entryCount == 0)
                }

                // Legal
                Section(header: Text("Legal")) {
                    Link(destination: URL(string: "https://focus-nexus-production.up.railway.app/privacy")!) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    Link(destination: URL(string: "https://focus-nexus-production.up.railway.app/support")!) {
                        Label("Support", systemImage: "questionmark.circle")
                    }
                }

                // Sign out
                Section {
                    Button(role: .destructive, action: { appState.signOut() }) {
                        HStack {
                            Spacer()
                            Text("Sign Out").font(.headline)
                            Spacer()
                        }
                    }
                }

                // Build 59 — WHICH build is this phone running? On 2026-09-03
                // Nick tested a Work-tab change that shipped in build 58 and
                // reported "Still shows" — and nothing in the app or on the
                // server could say whether TestFlight had actually updated his
                // install. Every bug report should be able to quote this line.
                Section {
                    HStack {
                        Spacer()
                        Text(Self.buildLabel)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .accessibilityIdentifier("more.buildLabel")
                        Spacer()
                    }
                }
                .listRowBackground(Color.clear)
            }
            .navigationTitle("More")
            .task(id: cookbookProbeKey) { await probeCookbook() }
            .alert("Log submitted", isPresented: $showLogSuccess) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Diagnostic log sent successfully.")
            }
            .alert("Submission failed", isPresented: $showLogError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Could not send the log. Try again when online.")
            }
        }
        .navigationViewStyle(.stack)
    }

    /// "Unity EMR 0.1.1 · Build 133" — straight from the bundle so it can
    /// never drift from what TestFlight shows. The staging app reads
    /// "Unity EMR Stg 0.1.1 · Build N · d2vx4uq6k3g4bo.cloudfront.net" (display
    /// name + API host come from the bundle too).
    static var buildLabel: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = (info["CFBundleShortVersionString"] as? String) ?? "?"
        let build = (info["CFBundleVersion"] as? String) ?? "?"
        let label = "\(AppEnvironment.displayName) \(version) · Build \(build)"
        return AppEnvironment.isStaging ? "\(label) · \(AppEnvironment.apiHost)" : label
    }

    private var cookbookProbeKey: String {
        "\(appState.mode == .server)-\(appState.isDemoMode)-\(appState.effectivelyOnline)-\(appState.serverStaff?.id ?? "")"
    }

    /// Server mode only (never mock / App Review demo). A transport failure
    /// keeps the last answer so the row doesn't flicker while offline.
    private func probeCookbook() async {
        guard appState.mode == .server, !appState.isDemoMode, appState.serverStaff != nil else {
            cookbookStatus = nil
            return
        }
        guard appState.effectivelyOnline else { return }
        do {
            cookbookStatus = try await CookbookAPI.shared.status()
        } catch {
            if case APIError.networkError = error { return }
            cookbookStatus = nil
        }
    }

    private func submitLog() {
        isSubmittingLog = true
        Task {
            let ok = await appState.submitDiagnosticLog()
            await MainActor.run {
                isSubmittingLog = false
                if ok {
                    showLogSuccess = true
                } else {
                    showLogError = true
                }
            }
        }
    }

    private func credIcon(_ status: CredentialStatus) -> some View {
        Group {
            switch status {
            case .valid:
                Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.success)
            case .expiringSoon:
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(Theme.warning)
            case .expired:
                Image(systemName: "xmark.circle.fill").foregroundColor(Theme.danger)
            }
        }
        .font(.title3)
    }
}
