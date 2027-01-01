import SwiftUI

struct RootView: View {
    @EnvironmentObject var appState: AppState

    /// Unity AI DEBUG-only: `-unityai-preview` launch argument renders the chat with a
    /// canned transcript (no network, no sign-in) for UI tests and screenshots.
    /// Compiled out of Release and of the live target entirely.
    private var unityPreviewRequested: Bool {
        #if UNITY_AI && DEBUG
        return ProcessInfo.processInfo.arguments.contains("-unityai-preview")
        #else
        return false
        #endif
    }

    var body: some View {
        Group {
            if appState.isLoggedIn {
                // Unity AI (2027-01-01): the staging target (UNITY_AI flag, see
                // Staging.xcconfig) is the Unity Assistant app — signed-in users land
                // in the full-screen chat, never the EVV visit home. The live target
                // does not define the flag and keeps MainTabView.
                #if UNITY_AI
                UnityAIRootView()
                #else
                MainTabView()
                #endif
            } else if unityPreviewRequested {
                #if UNITY_AI && DEBUG
                UnityAIRootView()
                #endif
            } else {
                LoginView()
            }
        }
        .alert("Error", isPresented: $appState.showServerError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(appState.serverError ?? "An unknown error occurred")
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject var appState: AppState
    // Forced-update gate (build 100, Todoist 6hcHPc4VFcRcFPCH). Rules arrive
    // on every server response; the verdict is recomputed locally against
    // the running build. Demo / mock mode is never blocked, and with no
    // rules ever received (fresh install offline) the app opens normally.
    @ObservedObject private var updateGate = AppUpdateGate.shared

    private var isUpdateBlocked: Bool {
        appState.mode == .server && !appState.isDemoMode && updateGate.isHardBlocked
    }

    var body: some View {
        if isUpdateBlocked {
            UpdateRequiredView()
        } else {
            tabs
        }
    }

    private var tabs: some View {
        VStack(spacing: 0) {
            if appState.isDemoMode {
                DemoModeBanner(isReviewDemo: true)
            } else if appState.mode == .mock {
                DemoModeBanner(isReviewDemo: false)
            }
            SyncStatusBanner()
            if appState.mode == .server && !appState.isDemoMode {
                AppUpdateBanner()
            }
            TabView {
                TodayView()
                    .tabItem { Label("Today", systemImage: "sun.max.fill") }
                ScheduleView()
                    .tabItem { Label("Schedule", systemImage: "calendar") }
                // Build 120 (Todoist 6hmMhF54WxwQfq3H): CLA-only staff
                // (server-driven appState.residentialOnly) have no visit
                // history to browse — the Visits/History tab is hidden for
                // them. Schedule stays (home shifts + open shifts live there).
                if !appState.residentialOnly {
                    HistoryView()
                        .tabItem { Label("History", systemImage: "clock.arrow.circlepath") }
                }
                // Work (build 29, Nick 2026-08-26): to-dos + forms +
                // acknowledgements + documents in one place, mirroring the web
                // dashboard's To-Do card. Schedule and History deliberately
                // stay separate (Nick rejected the Visits merge).
                // ⚠️ 5 tabs is iOS's hard cap — there is ZERO headroom left.
                WorkView()
                    .tabItem { Label("Work", systemImage: "checklist") }
                    .badge(appState.workOpenCount)
                MoreView()
                    .tabItem { Label("More", systemImage: "ellipsis.circle.fill") }
            }
        }
    }
}

// MARK: - Demo Mode Banner

struct DemoModeBanner: View {
    var isReviewDemo: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isReviewDemo ? "exclamationmark.triangle.fill" : "theatermasks.fill")
                .font(.caption2)
            Text(isReviewDemo ? "DEMO MODE — Not real data" : "DEMO — sample data, nothing syncs")
                .font(.caption.weight(.semibold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(Color.orange)
    }
}

// MARK: - Passive sync-status banner

/// Always-visible thin banner showing current sync state. No manual action
/// required — auto-sync handles everything.  A manual "Sync" button is
/// available as an optional fallback only when items are queued and online.
struct SyncStatusBanner: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        HStack(spacing: 8) {
            if appState.isSyncing {
                // ⏳ Actively syncing
                ProgressView()
                    .scaleEffect(0.7)
                Text("Syncing…")
                    .font(.footnote.weight(.medium))
            } else if !appState.effectivelyOnline {
                // 📡 Offline
                Image(systemName: "wifi.slash")
                    .font(.footnote)
                    .foregroundColor(Theme.danger)
                if appState.pendingSyncCount > 0 {
                    Text("\(appState.pendingSyncCount) item\(appState.pendingSyncCount == 1 ? "" : "s") queued — will sync automatically")
                        .font(.footnote.weight(.medium))
                } else {
                    Text("Offline")
                        .font(.footnote.weight(.medium))
                }
            } else if appState.pendingSyncCount > 0 {
                // Online with items pending (brief window before debounced sync fires)
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.footnote)
                Text("Syncing \(appState.pendingSyncCount) item\(appState.pendingSyncCount == 1 ? "" : "s")…")
                    .font(.footnote.weight(.medium))
                Spacer()
                // Optional manual fallback
                Button("Sync Now") { appState.syncNow() }
                    .font(.footnote.weight(.semibold))
            } else if appState.backgroundRefreshFailedAt != nil {
                // ⚠️ Build 82 — a background refresh failed even after the
                // transport retries, while we believe we're online. Passive
                // copy in the sync banner's own voice; the screens still show
                // their last synced data. Replaces the modal "Connection
                // error" alert on app resume.
                Image(systemName: "exclamationmark.arrow.triangle.2.circlepath")
                    .font(.footnote)
                    .foregroundColor(Theme.warning)
                Text("Couldn\u{2019}t reach the server \u{2014} will retry automatically")
                    .font(.footnote.weight(.medium))
                Spacer()
                Button("Retry") { appState.syncNow() }
                    .font(.footnote.weight(.semibold))
            } else {
                // ✓ Everything synced
                Image(systemName: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundColor(Theme.success)
                Text("Synced \(appState.lastSyncRelativeText)")
                    .font(.footnote.weight(.medium))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bannerBackground)
        .foregroundColor(.primary)
    }

    private var bannerBackground: some View {
        Group {
            if appState.isSyncing || appState.pendingSyncCount > 0
                || (appState.effectivelyOnline && appState.backgroundRefreshFailedAt != nil) {
                Theme.warning.opacity(0.18)
            } else if !appState.effectivelyOnline {
                Theme.danger.opacity(0.14)
            } else {
                Theme.success.opacity(0.12)
            }
        }
    }
}
