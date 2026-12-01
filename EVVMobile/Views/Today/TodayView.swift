import SwiftUI

struct TodayView: View {
    @EnvironmentObject var appState: AppState
    /// Group home shift state (card 4) — refreshed alongside shifts.
    @ObservedObject private var homeStore = HomeShiftStore.shared
    @State private var clockInTarget: Visit?
    @State private var showUnscheduled = false
    @State private var showNonBillable = false
    @State private var noteVisit: Visit?
    /// Build 71 — missed scheduled shift being resolved (server v0.4.505).
    @State private var missedTarget: MissedShiftItem?
    /// Server v0.4.662 — the forgotten shift being clocked out (assisted).
    @State private var assistTarget: ForgottenShiftOffer?
    /// Build 129 — Seizure Log card payload (GET /api/me/seizure-log). Loaded
    /// HERE, not inside the card: build 128 hung `.task` on a Group that was
    /// empty until the load finished, and SwiftUI never runs modifiers on an
    /// empty Group — so the request never fired and the card never appeared.
    @State private var seizureInfo: SeizureLogInfo?

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case ..<12: return "Good morning"
        case ..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private var dateText: String {
        let f = DateFormatter()
        f.dateFormat = "EEEE, MMMM d"
        return f.string(from: Date())
    }

    private var upcoming: [Visit] {
        let base = appState.mode == .server ? appState.todayOnlyVisits : appState.todayVisits
        return base
            .filter { $0.status == .scheduled }
            .sorted { $0.scheduledStart < $1.scheduledStart }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    // Build 113 (Todoist 6hhV73x6wwQR5jHq) — Nick: ONE prompt for
                    // an open visit from an earlier day. The yellow "Clock out of
                    // your last shift?" card (v0.4.662) and the red "You're still
                    // clocked in on … from yesterday" banner (build 83) are gone;
                    // the STILL CLOCKED IN visit card below is the only one left.
                    // `refreshForgottenShift()` still runs so the server's
                    // suggested time feeds the late warning in ClockOutFlow.

                    // Build 87 — "verify you're here" (server v0.4.615): a
                    // partner clocked in on a 2:1 and named ME. Above the
                    // active-visit card: it is a 120-second countdown.
                    if appState.mode == .server {
                        ForEach(appState.twoToOnePending) { req in
                            TwoToOneVerifyBanner(request: req)
                        }
                    }

                    if appState.activeVisit != nil {
                        ActiveVisitCard()
                    }

                    // eMAR (v0.4.274): meds are time-bound — deliberately ABOVE
                    // the pending-sync block and incomplete notes. A missed med
                    // is more urgent than an unsynced note. Hidden entirely when
                    // the staff member has no eMAR-enabled individuals today.
                    if appState.mode == .server
                        && (!appState.dueMedications.isEmpty || !appState.prnMedications.isEmpty
                            || !appState.correctableMedications.isEmpty) {
                        MedicationsDueCard()
                    }

                    // Seizure Log (build 128/129, server v0.4.839): sits with the
                    // eMAR card and, like it, is hidden entirely unless the role
                    // may log seizures (canLogSeizures) AND the staff member has
                    // individuals today (GET /api/me/seizure-log).
                    if appState.mode == .server, let info = seizureInfo,
                       info.enabled, !info.clients.isEmpty {
                        SeizureLogCard(info: info) { Task { await refreshSeizureLog() } }
                    }

                    // Pending sync items shown above incomplete notes
                    if !appState.offlineQueue.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.triangle.2.circlepath.icloud")
                                    .foregroundColor(Theme.warning)
                                Text("Pending Sync")
                                    .font(.headline)
                            }
                            Text("\(appState.offlineQueue.count) action(s) saved locally \u{2014} will sync when you\u{2019}re back online.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            ForEach(appState.offlineQueue) { action in
                                HStack(spacing: 8) {
                                    Image(systemName: queuedActionIcon(action.type))
                                        .foregroundColor(Theme.warning)
                                        .font(.caption)
                                    Text(queuedActionLabel(action))
                                        .font(.caption)
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text(relativeTime(action.createdAt))
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .padding(14)
                        .background(Theme.warning.opacity(0.1))
                        .cornerRadius(12)
                    }

                    // Build 71 — scheduled shifts that were never started and
                    // still owe a reason (server v0.4.505). Above the incomplete
                    // notes: a shift with NO visit at all outranks a visit with
                    // an unfinished note. Server mode only — the list is derived
                    // server-side and never cached.
                    if appState.mode == .server {
                        ForEach(appState.missedShifts) { item in
                            MissedShiftCard(item: item, isOffline: !appState.effectivelyOnline) {
                                missedTarget = item
                            }
                        }
                    }

                    ForEach(appState.incompleteNoteVisits) { visit in
                        IncompleteNoteCard(visit: visit, isOffline: !appState.effectivelyOnline) {
                            noteVisit = visit
                        }
                    }

                    if appState.isLoadingShifts {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Loading shifts\u{2026}")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }

                    // Build 120 (Todoist 6hmMhF54WxwQfq3H) — CLA-only staff
                    // (server says residentialOnly): no visit surfaces. Up Next,
                    // the visits empty state and Start Unscheduled Visit are
                    // hidden; the home shift card leads. Cards that only exist
                    // when a visit ALREADY exists (still clocked in, incomplete
                    // note, missed shift) stay so legacy work can be closed out.
                    if !appState.residentialOnly && !upcoming.isEmpty {
                        Text("Up Next")
                            .font(.title3.bold())
                            .padding(.top, 4)
                        ForEach(upcoming) { visit in
                            UpNextCard(visit: visit) {
                                clockInTarget = visit
                            }
                        }
                    }

                    // Group home shift (epic 6hhHw5PWcCV3pM9q card 4): the
                    // open home punch, or the home + Clock in, or the error.
                    // Never silently blank when the staff has a home.
                    if appState.mode == .server && homeStore.hasHomeContent {
                        HomeShiftCard()
                    }

                    if appState.residentialOnly && appState.mode == .server && !appState.isLoadingShifts && !homeStore.hasHomeContent {
                        VStack(spacing: 10) {
                            Image(systemName: "house")
                                .font(.largeTitle)
                                .foregroundColor(.secondary)
                            Text("No home shift found yet \u{2014} pull to refresh, or ask your supervisor to check your home assignment.")
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }

                    if !appState.residentialOnly && appState.mode == .server && !appState.isLoadingShifts && appState.activeVisit == nil && upcoming.isEmpty && appState.incompleteNoteVisits.isEmpty && appState.missedShifts.isEmpty && !homeStore.hasHomeContent {
                        VStack(spacing: 10) {
                            Image(systemName: "calendar.badge.checkmark")
                                .font(.largeTitle)
                                .foregroundColor(.secondary)
                            Text("No shifts today \u{2014} check the Schedule tab for upcoming and open shifts.")
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    }

                    otherActions
                }
                .padding(16)
            }
            .refreshable {
                if appState.mode == .server {
                    await appState.refreshServerShifts()
                    await homeStore.refresh()
                    // Build 70 — the incomplete-documentation cards for
                    // PREVIOUS dates come from historyVisits
                    // (GET /api/me/visits); /api/me/shifts is today-forward
                    // only. A pull-to-refresh on Today has to refresh the
                    // data Today actually renders.
                    await appState.refreshHistory()
                    await appState.refreshDueMedications()
                    await appState.refreshMissedShifts()
                    await appState.refreshForgottenShift()
                    await refreshSeizureLog()
                } else {
                    appState.syncNow()
                    // Brief delay so the spinner is visible in mock mode
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            .background(Theme.screenBackground.ignoresSafeArea())
            .navigationBarHidden(true)
            .task(id: appState.mode == .server && appState.effectivelyOnline) {
                await refreshSeizureLog()
            }
            .onAppear {
                // Warm up GPS as soon as the Today screen shows so a clock-in
                // moments later can use the cached fix instead of waiting.
                LocationManager.shared.warmUp()
                // Build 70 — Today renders incomplete-documentation cards for
                // PREVIOUS dates out of historyVisits, so Today has to be one
                // of the screens that keeps History warm. Debounced (the
                // build-53 helper) so tab-flipping does not hammer
                // /api/me/visits, and deliberately NOT awaited on the view's
                // own task — refreshHistory() runs unstructured internally
                // precisely because SwiftUI cancels these.
                if appState.mode == .server {
                    Task { await appState.refreshHistoryIfStale() }
                    Task { await appState.refreshForgottenShift() }
                    Task { await homeStore.refresh() }
                }
            }
            .sheet(item: $clockInTarget) { visit in
                if visit.requiresClockIn {
                    ClockInConfirmSheet(visit: visit)
                } else {
                    // Service doesn't require clock-in: manual time entry
                    ManualTimeEntrySheet(visit: visit)
                }
            }
            .sheet(item: $assistTarget) { offer in
                AssistedClockOutSheet(offer: offer)
                    .environmentObject(appState)
            }
            .sheet(isPresented: $showUnscheduled) {
                UnscheduledVisitSheet()
            }
            .sheet(isPresented: $showNonBillable) {
                NonBillableSheet()
            }
            .sheet(item: $noteVisit) { visit in
                NavigationView {
                    DocumentationView(visit: visit)
                }
            }
            .sheet(item: $missedTarget, onDismiss: {
                // Either path changes what the server derives (a reason
                // recorded, or a pending visit now covering the shift) —
                // re-read the list and History so the card and the ⏳ badge
                // reflect the server, never a local guess.
                Task {
                    await appState.refreshMissedShifts()
                    await appState.refreshHistory()
                }
            }) { item in
                MissedShiftResolveSheet(item: item)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(greeting), \(appState.currentStaff.name.split(separator: " ").first.map(String.init) ?? "")")
                    .font(.title2.bold())
                Text(dateText)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
            syncChip
        }
    }

    @ViewBuilder
    private var syncChip: some View {
        if appState.isSyncing {
            HStack(spacing: 5) {
                ProgressView().scaleEffect(0.6)
                Text("Syncing")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } else if !appState.effectivelyOnline {
            HStack(spacing: 5) {
                Image(systemName: "wifi.slash")
                    .font(.caption2)
                    .foregroundColor(Theme.danger)
                Text("Offline")
                    .font(.caption)
                    .foregroundColor(Theme.danger)
            }
        } else if appState.pendingSyncCount > 0 {
            HStack(spacing: 5) {
                Circle()
                    .fill(Theme.warning)
                    .frame(width: 8, height: 8)
                Text("\(appState.pendingSyncCount) pending")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } else {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundColor(Theme.success)
                Text("Synced")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var otherActions: some View {
        VStack(spacing: 12) {
            // One active visit at a time: block starting an unscheduled visit
            // while any visit is running (scheduled or unscheduled).
            // Build 120: hidden entirely for CLA-only (residentialOnly) staff.
            // Build 125 (Todoist 6j298WCg3rRRQWPH): also hidden for home-only
            // scope (CLA-only Nurse / Program Manager) — web My Day parity.
            if appState.canStartUnscheduledVisit {
                Button(action: { showUnscheduled = true }) {
                    Label("Start Unscheduled Visit", systemImage: "plus.circle.fill")
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(appState.hasActiveVisit)
                .opacity(appState.hasActiveVisit ? 0.5 : 1)

                if appState.hasActiveVisit {
                    Text("Clock out of your current visit first.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Button(action: { showNonBillable = true }) {
                Label("Non-Billable Time", systemImage: "briefcase.fill")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(.top, 8)
    }
}

// MARK: - Offline queue display helpers

private func queuedActionIcon(_ type: QueuedAction.ActionType) -> String {
    switch type {
    case .clockIn: return "play.circle"
    case .clockOut: return "stop.circle"
    case .addNote: return "square.and.pencil"
    case .nonBillable: return "briefcase"
    case .unscheduledVisit: return "plus.circle"
    case .timeFix: return "clock.arrow.2.circlepath"
    case .manualTime: return "pencil.circle"
    }
}

private func queuedActionLabel(_ action: QueuedAction) -> String {
    switch action.type {
    case .clockIn: return "Clock in"
    case .clockOut: return "Clock out"
    case .addNote: return "Note"
    case .nonBillable: return "Non-billable time"
    case .unscheduledVisit:
        if let name = action.unschedClientName {
            return "Unscheduled visit \u{2014} \(name)"
        }
        return "Unscheduled visit"
    case .timeFix: return "Change request"
    case .manualTime: return "Manual time entry"
    }
}

private func relativeTime(_ date: Date) -> String {
    let seconds = Int(Date().timeIntervalSince(date))
    if seconds < 60 { return "just now" }
    let minutes = seconds / 60
    if minutes < 60 { return "\(minutes)m ago" }
    let hours = minutes / 60
    return "\(hours)h ago"
}

struct IncompleteNoteCard: View {
    let visit: Visit
    var isOffline: Bool = false
    let onFinish: () -> Void

    /// Notes are due the same day as the visit — once midnight passes, the
    /// card escalates from the yellow "Incomplete" state to a red LATE state.
    private var isLate: Bool { visit.noteIsLate }

    private var accent: Color { isLate ? Theme.danger : Theme.warning }

    private var whenText: String {
        let day = DateFormatter()
        day.dateFormat = "EEE, MMM d"
        let time = DateFormatter()
        time.dateFormat = "h:mm a"
        let start = visit.actualStart ?? visit.scheduledStart
        if Calendar.current.isDateInToday(start) {
            return "today, \(time.string(from: start))"
        }
        if Calendar.current.isDateInYesterday(start) {
            return "yesterday"
        }
        return day.string(from: start)
    }

    private var titleText: String {
        isLate
            ? "LATE \u{2014} note for \(visit.client.name), \(whenText)"
            : "Incomplete note \u{2014} \(visit.client.name), \(whenText)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: isLate ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(accent)
                Text(titleText)
                    .font(.subheadline.weight(.semibold))
                Spacer()
            }
            if isLate {
                Text("Notes are due the same day as the visit. This one is past due and flagged for your manager.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Button(action: onFinish) {
                Label("Finish Note", systemImage: "square.and.pencil")
            }
            .buttonStyle(PrimaryButtonStyle(color: isOffline ? .gray : accent))
            .disabled(isOffline)
            if isOffline {
                Label("Requires internet connection", systemImage: "wifi.slash")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(14)
        .background(accent.opacity(0.12))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(accent.opacity(0.5), lineWidth: 1)
        )
        .cornerRadius(14)
    }
}

// Build 113 — StaleOpenVisitBanner (build 83) and ForgottenShiftCard (v0.4.662)
// removed: Nick wants ONE prompt for a forgotten visit (the STILL CLOCKED IN
// card). The late warning now lives in ClockOutFlow.


// MARK: - 2:1 second-staff verification (build 87, server v0.4.615)

/// "Nick clocked in with Dustin Sackett at 2:33 PM and named you as the
/// second staff. Confirm within 1:58." — the prompt Nick asked for (#evv
/// 2026-09-22: "it will appear on their phone/Today 'Hey you need to verify
/// you're here'"). Confirming records MY visit on the partner's shift at the
/// partner's clock-in (the EARLIEST) with MY GPS — that is how the pair stays
/// matched for Sandata. Counts down locally off `expiresAt`; the AppState
/// poll (5 s) drops the banner when the server says expired/handled.
/// Lives in TodayView.swift on purpose — no new file, no hand-edited pbxproj.
struct TwoToOneVerifyBanner: View {
    @EnvironmentObject var appState: AppState
    let request: ServerTwoToOneRequest
    @State private var isSubmitting = false
    @State private var error: String?
    @State private var confirmedMessage: String?

    private func fmt(_ secs: Int) -> String { String(format: "%d:%02d", secs / 60, secs % 60) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = request.secondsRemaining(at: ctx.date)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "person.2.wave.2.fill")
                        .foregroundColor(Theme.warning)
                    Text("Verify you're here")
                        .font(.headline)
                    Spacer()
                    Text(left > 0 ? fmt(left) : "expired")
                        .font(.system(.title3, design: .monospaced).weight(.bold))
                        .foregroundColor(left <= 15 ? Theme.danger : Theme.warning)
                        .accessibilityIdentifier("twoToOne.countdown")
                }
                Text("\(request.requestedBy.name) clocked in with \(request.individual?.name ?? "an individual") at \(request.clockIn ?? "—") on a 2:1 service and named you as the second staff member.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Confirm and your visit is recorded with the same clock-in time (\(request.clockIn ?? "—")) and your own location — so the pair matches for EVV. Nothing is recorded if the timer runs out.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let e = error {
                    Label(e, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let m = confirmedMessage {
                    Label(m, systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Theme.success)
                } else {
                    HStack(spacing: 10) {
                        Button {
                            Task { @MainActor in
                                isSubmitting = true
                                if let e = await appState.declineTwoToOne(request) { error = e }
                                isSubmitting = false
                            }
                        } label: {
                            Text("Not here")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(isSubmitting)
                        Button {
                            Task { @MainActor in
                                isSubmitting = true
                                error = nil
                                let outcome = await appState.confirmTwoToOne(request)
                                isSubmitting = false
                                switch outcome {
                                case .synced, .queued:
                                    confirmedMessage = "Confirmed — clocked in at \(request.clockIn ?? "the matched time")"
                                case .rejected(let msg): error = msg
                                case .stillClockedIn(let msg, _): error = msg
                                }
                            }
                        } label: {
                            if isSubmitting {
                                HStack { ProgressView().tint(.white); Text("Confirming…") }
                            } else {
                                Label("I'm here — confirm", systemImage: "checkmark.circle.fill")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle(color: Theme.success, enabled: !isSubmitting && left > 0 && !appState.hasActiveVisit))
                        .disabled(isSubmitting || left <= 0 || appState.hasActiveVisit)
                        .accessibilityIdentifier("twoToOne.confirm")
                    }
                    if appState.hasActiveVisit {
                        Text("Clock out of your current visit first.")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(14)
            .background(Theme.warning.opacity(0.14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.warning.opacity(0.6), lineWidth: 1))
            .cornerRadius(14)
            .accessibilityIdentifier("twoToOne.banner")
        }
    }
}

/// The "who is the second staff member?" picker shared by the scheduled
/// Clock In sheet, the Unscheduled sheet and the active-visit "Request
/// again" button. Loads `GET /two-to-one/candidates` (the scheduler's own
/// eligibility rule); an already-scheduled partner is pre-selected. Selecting
/// someone never clocks them in — the server sends them the verify prompt.
struct TwoToOneStaffPicker: View {
    /// The individual (server id) the partner must be eligible for.
    let clientId: String?
    var shiftId: Int? = nil
    /// Service code or description (needed on the unscheduled path).
    var service: String? = nil
    @Binding var selection: String?
    /// Header copy differs between "pick before you punch" and "request again".
    var compact: Bool = false

    @State private var candidates: [TwoToOneCandidate] = []
    @State private var windowSec: Int = 120
    @State private var loading = true
    @State private var loadError: String?
    @State private var loadedKey = ""

    private var key: String { "\(clientId ?? "")|\(shiftId.map(String.init) ?? "")|\(service ?? "")" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !compact {
                Label("Second staff member (2:1)", systemImage: "person.2.fill")
                    .font(.subheadline.weight(.semibold))
            }
            if loading {
                HStack(spacing: 8) { ProgressView().scaleEffect(0.8); Text("Loading staff…").font(.caption).foregroundColor(.secondary) }
            } else if let e = loadError {
                Label(e, systemImage: "exclamationmark.triangle").font(.caption).foregroundColor(Theme.danger)
            } else if candidates.isEmpty {
                Text("No other staff are eligible for this individual.").font(.caption).foregroundColor(.secondary)
            } else {
                Picker("Second staff", selection: Binding(get: { selection ?? "" }, set: { selection = $0.isEmpty ? nil : $0 })) {
                    Text("Nobody yet").tag("")
                    ForEach(candidates) { c in
                        Text(c.name + ((c.onShift ?? false) ? " · scheduled" : "")).tag(c.staffId)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("twoToOne.picker")
            }
            Text("They get a “verify you're here” prompt on their phone and \(windowSec) seconds to confirm. Their visit is recorded with your clock-in time so the pair matches for EVV. Choosing nobody clocks you in alone; you can request them later from your visit.")
                .font(.caption2)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task(id: key) { await load() }
    }

    @MainActor
    private func load() async {
        guard loadedKey != key else { return }
        loadedKey = key
        loading = true; loadError = nil
        do {
            let r = try await APIClient.shared.fetchTwoToOneCandidates(clientId: clientId, shiftId: shiftId, service: service)
            candidates = r.candidates
            if let w = r.windowSec, w > 0 { windowSec = w }
            if selection == nil, let pre = r.candidates.first(where: { $0.onShift ?? false }) { selection = pre.staffId }
            if let sel = selection, !r.candidates.contains(where: { $0.staffId == sel }) { selection = nil }
        } catch {
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
            candidates = []
        }
        loading = false
    }
}

/// "Request second staff" / "Request again" from the active-visit card.
struct TwoToOneRequestSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let visit: Visit
    @State private var selection: String?
    @State private var isSubmitting = false
    @State private var error: String?

    var body: some View {
        NavigationView {
            Form {
                Section(footer: Text("This is a 2:1 service. The person you pick is asked to verify they're here; if they confirm in time their visit is recorded at your clock-in (\(visit.actualStart.map { Self.timeLabel($0) } ?? "—")). If the timer runs out, nothing is recorded for them and you can request again.")) {
                    TwoToOneStaffPicker(clientId: visit.serverIndividualId, shiftId: visit.serverShiftId, service: nil, selection: $selection, compact: true)
                }
                if let e = error {
                    Section { Label(e, systemImage: "exclamationmark.triangle.fill").foregroundColor(Theme.danger).font(.subheadline) }
                }
                Section {
                    Button {
                        guard let sel = selection, let vid = visit.serverVisitId else { return }
                        Task { @MainActor in
                            isSubmitting = true; error = nil
                            if let e = await appState.requestTwoToOne(serverVisitId: vid, secondStaffId: sel) {
                                error = e
                            } else {
                                dismiss()
                            }
                            isSubmitting = false
                        }
                    } label: {
                        if isSubmitting { HStack { ProgressView(); Text("Sending…") } }
                        else { Label("Send verification request", systemImage: "paperplane.fill") }
                    }
                    .disabled(selection == nil || isSubmitting || visit.serverVisitId == nil)
                }
            }
            .navigationTitle("Second staff")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    static func timeLabel(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "h:mm a"; return f.string(from: d)
    }
}


// MARK: - Assisted clock-out for a forgotten shift (server v0.4.662)
//
// Todoist 6hg2MJ8rwRrQ5RPH — Nick: "You have to clock out of your last shift.
// Would you like me to do that now?" The SERVER picks the visit (another day,
// or open past the long-shift warning) and proposes the time; the staff member
// may edit it. Confirming files a time-fix REQUEST a manager approves — the
// app never stamps a clock-out on a forgotten visit by itself. "Not now"
// sends nothing.

struct ForgottenShiftOffer: Identifiable, Equatable {
    /// Server visit id (V-xxxx).
    let id: String
    let prompt: String
    let individualName: String?
    let date: String?
    let clockIn: String?
    let proposed: ProposedClockOut

    /// The proposed time as a Date. Build 113: built on `proposed.date`
    /// (YYYY-MM-DD, agency time) when the server sends one — before, it was
    /// stamped on TODAY, so a visit from yesterday compared wrong. Falls back
    /// to today's date when the server sends only a time.
    /// The server (`long-shift.js` proposeClockOut) already rolls the date
    /// past midnight (`addDaysIso(visit.date, floor(minutes / 1440))`), so
    /// `proposed.date` IS the clock-out day — no after-midnight fix-up here.
    /// Only other caller is AssistedClockOutSheet, which sends hour+minute
    /// only (`serverTimeLabel`), so the date is harmless there.
    var proposedDate: Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "h:mm a"
        guard let t = f.date(from: proposed.time) else { return Date() }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let hm = cal.dateComponents([.hour, .minute], from: t)
        var day = Date()
        if let iso = proposed.date {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone(identifier: "America/New_York")
            df.dateFormat = "yyyy-MM-dd"
            if let d = df.date(from: iso) { day = d }
        }
        return cal.date(bySettingHour: hm.hour ?? 0, minute: hm.minute ?? 0, second: 0, of: day) ?? Date()
    }
}


struct AssistedClockOutSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let offer: ForgottenShiftOffer

    @State private var finishedAt: Date
    @State private var reason: String = "Forgot to clock out \u{2014} assisted clock-out at next clock-in"
    @State private var isSubmitting = false
    @State private var submitError: String?

    init(offer: ForgottenShiftOffer) {
        self.offer = offer
        _finishedAt = State(initialValue: offer.proposedDate)
    }

    private var hint: String {
        var s = "Suggested: \(offer.proposed.time)"
        if let d = offer.proposed.date { s += " on \(d)" }
        switch offer.proposed.source {
        case "scheduled_end": s += " (the scheduled end)"
        case "default_length": s += " (a typical shift length)"
        default: break
        }
        return s + ". A time earlier than the clock-in counts as after midnight."
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Text(offer.prompt)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section(header: Text("What time did you actually finish?"), footer: Text(hint)) {
                    DatePicker("Clock-out time", selection: $finishedAt, displayedComponents: .hourAndMinute)
                }
                Section(header: Text("Reason"), footer: Text("Your manager approves this time before it counts.")) {
                    TextEditor(text: $reason)
                        .frame(minHeight: 70)
                }
                if let err = submitError {
                    Section {
                        Text(err)
                            .font(.footnote)
                            .foregroundColor(Theme.danger)
                    }
                }
                Section {
                    Button {
                        Task {
                            isSubmitting = true
                            submitError = nil
                            let err = await appState.submitAssistedClockOut(
                                visitId: offer.id, finishedAt: finishedAt,
                                reason: reason.trimmingCharacters(in: .whitespacesAndNewlines))
                            isSubmitting = false
                            if let err = err { submitError = err } else { dismiss() }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if isSubmitting { ProgressView() } else { Text("Clock out & continue").bold() }
                            Spacer()
                        }
                    }
                    .disabled(isSubmitting)
                }
            }
            .navigationTitle("Clock out")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { dismiss() }
                        .disabled(isSubmitting)
                }
            }
        }
    }
}


// MARK: - Seizure Log card (build 128 / server v0.4.839)
// Nick (#evv 2026-11-30): "Create a new feature... Must be accessible via the
// app like the eMAR. It's a seizure log. When someone logs a seizure it would
// ask the info from the client's seizure action plan. It should verify they
// followed the seizure action plan and ask what steps were taken."
//
// The card lists today's individuals (GET /api/me/seizure-log — server-side
// scope + the canLogSeizures role permission; old servers 404 → card hidden).
// Tapping one opens the SERVER'S seizure-log form for that individual in the
// in-app signed-in web view (POST /web-session/handoff, build 97) — the same
// path Work-tab forms use, so the plan checklist, its validation and every
// permission check live in ONE place (evv-poc seizure-log.js). Online-only by
// construction, like recording a medication: nothing is queued offline.
struct SeizureLogClient: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let hasPlan: Bool
    let webPath: String
}

struct SeizureLogInfo: Decodable {
    let enabled: Bool
    let webPath: String?
    let logsPath: String?
    let clients: [SeizureLogClient]
}

private struct SeizureSafariItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

extension TodayView {
    /// Online + server mode only; a failed fetch keeps the last payload (a
    /// blip must not flash the card away mid-shift).
    func refreshSeizureLog() async {
        guard appState.mode == .server, appState.effectivelyOnline else { return }
        if let fresh = try? await APIClient.shared.fetchSeizureLogInfo() {
            await MainActor.run { seizureInfo = fresh }
        }
    }
}

struct SeizureLogCard: View {
    @EnvironmentObject var appState: AppState
    let info: SeizureLogInfo
    /// Called when the web form sheet closes, so the list re-reads.
    var onDismiss: () -> Void = {}
    @State private var safariItem: SeizureSafariItem?

    private var online: Bool { appState.effectivelyOnline }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("🧠")
                Text("Seizure Log")
                    .font(.headline)
            }
            Text("Someone had a seizure? Log it and confirm the steps of their Seizure Action Plan.")
                .font(.caption)
                .foregroundColor(.secondary)
            ForEach(info.clients) { client in
                Button { open(client.webPath) } label: {
                    HStack(spacing: 8) {
                        Text(client.name)
                            .foregroundColor(.primary)
                        Spacer()
                        if client.hasPlan {
                            Text("Action plan")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.success.opacity(0.15))
                                .foregroundColor(Theme.success)
                                .cornerRadius(5)
                        } else {
                            Text("No action plan")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.warning.opacity(0.18))
                                .cornerRadius(5)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!online)
                .accessibilityIdentifier("seizureLogClient_\(client.id)")
            }
            HStack(spacing: 16) {
                Button { open(info.webPath ?? "/seizure-log/new") } label: {
                    Label("Someone else\u{2026}", systemImage: "plus.circle")
                        .font(.subheadline)
                }
                .disabled(!online)
                .accessibilityIdentifier("seizureLogNew")
                Button { open(info.logsPath ?? "/seizure-logs") } label: {
                    Text("My logs").font(.subheadline)
                }
                .disabled(!online)
                .accessibilityIdentifier("seizureLogMyLogs")
            }
            if !online {
                Text("Reconnect to log a seizure.")
                    .font(.caption)
                    .foregroundColor(Theme.warning)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardBackground)
        .cornerRadius(14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("seizureLogCard")
        .sheet(item: $safariItem, onDismiss: onDismiss) { item in
            SafariView(url: item.url)
        }
    }

    private func open(_ path: String) {
        Task {
            guard let url = await APIClient.shared.portalURL(for: path) else { return }
            await MainActor.run { safariItem = SeizureSafariItem(url: url) }
        }
    }
}
