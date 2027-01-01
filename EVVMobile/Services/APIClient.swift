import Foundation

// MARK: - API Response Types (Codable)

struct LoginRequest: Encodable {
    let email: String
    let password: String
}

struct GoogleLoginRequest: Encodable {
    let idToken: String
}

struct LoginResponse: Decodable {
    let token: String
    let staff: ServerStaff
}

struct TokenRefreshResponse: Decodable {
    let token: String
}

struct ServerStaff: Decodable {
    let id: String
    let name: String
    let email: String
    let department: String
    let departmentName: String
    /// Build 120 (Todoist 6hmMhF54WxwQfq3H) — server v0.4.725 says TRUE when
    /// every department this staff belongs to is a flagged group home
    /// (CLA-only). The app then hides its visit surfaces and leads with the
    /// home shift. Server-driven — never inferred from department names.
    /// Older servers omit the key → nil → unchanged behaviour.
    let residentialOnly: Bool?
    /// Build 125 (Todoist 6j298WCg3rRRQWPH) — server v0.4.822: TRUE when the
    /// staff's whole visible scope is group homes (CLA-only Nurse / PM).
    /// Hides Start Unscheduled Visit. Optional; older servers omit it.
    let homeOnlyScope: Bool?
}

struct ServerIndividual: Decodable {
    let id: String
    let name: String
    /// Client's home/service address (from the dashboard client record).
    let address: String?
    /// Geofence radius in feet (from the dashboard client record).
    let geofence: Int?
}

struct ServerPartner: Decodable {
    let staffId: String
    let name: String
}

/// An unsigned MANDATORY document the signed-in staff member still owes for
/// an individual (server per-shift `pending_acknowledgements`, and — build 90 /
/// server v0.4.623 — the documentation template's `pendingAcknowledgements`).
/// The shape is identical on both surfaces; `individualName`/`signPath` are
/// only on the documentation payload.
struct ServerPendingAcknowledgement: Decodable, Hashable, Identifiable {
    let docId: Int
    let docName: String
    let docType: String?
    let individualId: String?
    let individualName: String?
    /// Web sign-off page, relative to the portal host. Defaults to the same
    /// page the Work tab's ack rows open.
    let signPath: String?
    var id: Int { docId }

    var resolvedSignPath: String { signPath ?? "/my-day/acknowledgements" }
}

struct ServerVisitInfo: Decodable {
    let id: String
    let clockIn: String
    let clockOut: String?
    let status: String?
    let minutes: Int?
    let docStatus: String?
    let hasNote: Bool?
    /// Build 119 / server v0.4.720 (Todoist 6hj3VCJQfgRFFW4q) — count of
    /// RECORDED eMAR doses documented on this visit. Older servers omit it.
    let medRecords: Int?
    /// Server v0.4.662 — an assisted clock-out is waiting for a manager: the
    /// visit has no clock-out yet but is NOT running. Older servers omit it.
    let assistedClockOutPending: Bool?
    /// Server v0.4.718 (6hj9Pchcr3vhVGgH) — "YYYY-MM-DD" the visit clocked
    /// out on, and the note deadline day (= clock-out day). Older servers omit
    /// both; null while clocked in.
    let clockOutDate: String?
    let noteDueDate: String?
}

// MARK: - Assisted clock-out (server v0.4.662)

struct ProposedClockOut: Decodable, Equatable {
    let time: String
    let date: String?
    /// "scheduled_end" | "default_length" | "now"
    let source: String?
    let minutes: Int?
}

struct OpenVisitsAssistResponse: Decodable {
    let openVisits: [OpenVisitAssistEntry]?
    let assistVisitId: String?
    let assistRecommended: Bool?
    let assistPrompt: String?
    let proposedClockOut: ProposedClockOut?
    let error: String?
}

struct OpenVisitAssistEntry: Decodable {
    let id: String
    let individualName: String?
    let date: String?
    let clockIn: String?
}

struct AssistedClockOutResponse: Decodable {
    let ok: Bool?
    let message: String?
    let exceptionIds: [String]?
}

struct ServerShiftVisitInfo: Decodable {
    let id: String
    let clientId: String?
    let clockIn: String?
    let clockOut: String?
    let status: String?
    let docStatus: String?
    let hasNote: Bool?
    /// Build 119 / server v0.4.720 (Todoist 6hj3VCJQfgRFFW4q) — count of
    /// RECORDED eMAR doses documented on this visit. Older servers omit it.
    let medRecords: Int?
}

struct ServerShift: Decodable {
    let id: Int
    let date: String
    let start: String
    let end: String
    let service: String?
    /// Human service name, added server v0.4.447 — older falls back to `service`.
    let serviceName: String?
    let ratio: String?
    let individual: ServerIndividual
    let location: String?
    let partners: [ServerPartner]?
    let myVisit: ServerVisitInfo?
    /// All visits for this shift (populated for 1:2 shifts)
    let myVisits: [ServerShiftVisitInfo]?
    /// Whether the shift's service requires live EVV punches (default true).
    /// Non-EVV services (e.g. Lifesharing per diem) use manual time entry.
    let evvRequired: Bool?
    /// Whether the service requires live clock in/out punches (default true).
    /// When false, staff can manually enter start/end times instead of punching.
    /// Decoupled from evvRequired — a service can be non-EVV but still require clock-in.
    let requiresClockIn: Bool?
    /// Whether GPS capture is required on punches for this service.
    let gpsRequired: Bool?
    /// Server v0.4.604 — true when this PRIOR-day shift is on the list only
    /// because the staff member is still clocked in on it (Today needs a
    /// Clock Out surface for a punch from another day). Older servers omit it.
    let openVisitCarryover: Bool?
    /// build 86 / server v0.4.614 — STAFFING derived from the SERVICE's ratio
    /// (staffing-ratio.js, the same helper the dashboard chips read). A 2:1
    /// service with only ONE staff assigned yet sends `needsSecondStaff: true`
    /// so the card can say "2:1 — second staff required" instead of a bare
    /// 2:1 badge. `requiredStaff` is 2 for a 2:1 service, else 1. Older
    /// servers omit both; the badge then falls back to ratio + empty partners.
    let needsSecondStaff: Bool?
    let requiredStaff: Int?
    /// build 89 / server v0.4.621 — open-shift pickups need a MANAGER'S
    /// approval. `claimRequested` is true on an open shift THIS staff member
    /// has already requested (render "Requested" instead of Pick Up);
    /// `requestedWeekdays` lists the weekdays of the shift's recurring rule
    /// they have a pending permanent request on. Older servers omit both.
    let claimRequested: Bool?
    let requestedWeekdays: [Int]?
    /// Build 90 (Todoist 6hXqxmCPjjhjCGHH) — the server has carried this per
    /// shift since v0.4.196; nothing read it until now. Unsigned mandatory
    /// documents for THIS shift's individual that the signed-in staff member
    /// owes. Drives the sign-off prompt on the clock-in sheet. Lenient:
    /// a malformed entry is dropped, never fails the whole shifts sync.
    let pendingAcknowledgements: [ServerPendingAcknowledgement]?

    enum CodingKeys: String, CodingKey {
        case id, date, start, end, service, serviceName, ratio, individual, location, partners, myVisit, myVisits
        case evvRequired, requiresClockIn, gpsRequired, openVisitCarryover, needsSecondStaff, requiredStaff
        case claimRequested, requestedWeekdays
        case pendingAcknowledgements = "pending_acknowledgements"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        date = try c.decode(String.self, forKey: .date)
        start = try c.decode(String.self, forKey: .start)
        end = try c.decode(String.self, forKey: .end)
        service = try c.decodeIfPresent(String.self, forKey: .service)
        serviceName = try c.decodeIfPresent(String.self, forKey: .serviceName)
        ratio = try c.decodeIfPresent(String.self, forKey: .ratio)
        individual = try c.decode(ServerIndividual.self, forKey: .individual)
        location = try c.decodeIfPresent(String.self, forKey: .location)
        partners = try c.decodeIfPresent([ServerPartner].self, forKey: .partners)
        myVisit = try c.decodeIfPresent(ServerVisitInfo.self, forKey: .myVisit)
        myVisits = try c.decodeIfPresent([ServerShiftVisitInfo].self, forKey: .myVisits)
        evvRequired = try c.decodeIfPresent(Bool.self, forKey: .evvRequired)
        requiresClockIn = try c.decodeIfPresent(Bool.self, forKey: .requiresClockIn)
        gpsRequired = try c.decodeIfPresent(Bool.self, forKey: .gpsRequired)
        openVisitCarryover = try c.decodeIfPresent(Bool.self, forKey: .openVisitCarryover)
        needsSecondStaff = try c.decodeIfPresent(Bool.self, forKey: .needsSecondStaff)
        requiredStaff = try c.decodeIfPresent(Int.self, forKey: .requiredStaff)
        claimRequested = try c.decodeIfPresent(Bool.self, forKey: .claimRequested)
        requestedWeekdays = try c.decodeIfPresent([Int].self, forKey: .requestedWeekdays)
        if let raw = try? c.decodeIfPresent([FailableDecodable<ServerPendingAcknowledgement>].self, forKey: .pendingAcknowledgements) {
            pendingAcknowledgements = raw.compactMap { $0.value }
        } else {
            pendingAcknowledgements = nil
        }
    }
}

struct ShiftsResponse: Decodable {
    let shifts: [ServerShift]
    let openShifts: [ServerShift]?
    /// Open RECURRING rules available for permanent weekday pickup
    /// (server v0.4.276). Older servers omit the key.
    let openRules: [ServerOpenRule]?
    /// The acting role's shift-request look-back window in days (server
    /// v0.4.400, per-role Settings value; default 7). Older servers omit it.
    let shiftRequestMaxDays: Int?
    /// The acting role's MANUAL-ENTRY back-date window in days (server
    /// v0.4.436, per-role Settings value; default 30, and **0 legitimately
    /// means "today only"**). Older servers omit the key — the unscheduled
    /// sheet then falls back to ManualSpan.defaultBackdateMaxDays and the POST
    /// remains the authority either way.
    let manualBackdateMaxDays: Int?
    /// Build 60 — the phone's missed-punch reminder policy (server v0.4.430):
    /// Settings → Punch Alerts' "Phone reminders" switch + the STAFF-leg
    /// minutes. Older servers omit it → no punch reminders are scheduled.
    let punchReminders: PunchReminderPolicy?
    /// Build 87 / server v0.4.615 — 2:1 SECOND-STAFF VERIFICATION state:
    /// `pending` = requests addressed to ME ("verify you're here", countdown +
    /// Confirm), `mine` = the latest request on each of MY running visits
    /// (waiting / expired / declined / confirmed). Older servers omit it.
    let twoToOneVerify: TwoToOneVerifyPayload?
    /// Build 120 — CLA-only staff flag (same meaning as ServerStaff
    /// .residentialOnly), refreshed on every shifts poll so a department
    /// change on the web takes effect without signing out. Optional.
    let residentialOnly: Bool?
    /// Build 125 — home-only scope flag (same meaning as ServerStaff
    /// .homeOnlyScope), refreshed on every shifts poll. Optional.
    let homeOnlyScope: Bool?
}

// MARK: - 2:1 second-staff verification (server v0.4.615, build 87)

/// One verification request row as the server describes it. `secondsLeft`
/// is the server's answer at fetch time; the banner counts down locally off
/// `expiresAt` (ISO 8601) so it stays honest between refreshes.
struct ServerTwoToOneRequest: Decodable, Identifiable {
    struct Person: Decodable { let staffId: String; let name: String }
    struct Individual: Decodable { let id: String; let name: String }
    let requestId: Int
    let shiftId: Int?
    let visitId: String?
    let requestedBy: Person
    let secondStaff: Person
    let individual: Individual?
    let service: String?
    let serviceName: String?
    /// The clock-in the confirmer's visit will be recorded at (the requester's
    /// punch — the EARLIEST of the pair).
    let clockIn: String?
    /// pending | confirmed | expired | declined | superseded | cancelled
    let status: String
    let expiresAt: String?
    let secondsLeft: Int?
    let windowSec: Int?
    let confirmedVisitId: String?
    var id: Int { requestId }

    var expiresDate: Date? {
        guard let s = expiresAt else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
    /// Seconds remaining RIGHT NOW (local clock), floored at 0.
    func secondsRemaining(at now: Date = Date()) -> Int {
        guard let exp = expiresDate else { return max(0, secondsLeft ?? 0) }
        return max(0, Int(ceil(exp.timeIntervalSince(now))))
    }
    var isPending: Bool { status == "pending" }
}

struct TwoToOneVerifyPayload: Decodable {
    let pending: [ServerTwoToOneRequest]
    let mine: [ServerTwoToOneRequest]
    let windowSec: Int?
}

/// GET /api/two-to-one/candidates — who may be named as the second staff.
struct TwoToOneCandidate: Decodable, Identifiable, Hashable {
    let staffId: String
    let name: String
    /// Already scheduled on this shift (pre-selected in the picker).
    let onShift: Bool?
    var id: String { staffId }
}

struct TwoToOneCandidatesResponse: Decodable {
    let candidates: [TwoToOneCandidate]
    let windowSec: Int?
    let ratio: String?
    let service: String?
}

struct TwoToOneRequestBody: Encodable { let secondStaffId: String }

struct TwoToOneRequestResponse: Decodable { let twoToOne: ServerTwoToOneRequest }

/// Success body of POST /api/two-to-one/:id/confirm — the SAME shape as a
/// clock-in (visit + visits) plus the match facts.
struct TwoToOneConfirmResponse: Decodable {
    struct Match: Decodable {
        let matched: Bool?
        let matchedClockIn: String?
        let requestId: Int?
        let fromVisitId: String?
        let fromStaff: String?
    }
    let visit: ServerVisitInfo
    let visits: [UnscheduledVisitCreated]?
    let twoToOne: Match?
}

/// An active, unassigned recurring schedule a staff member can permanently
/// claim one weekday of ("I'll take Mondays") — GET /api/me/shifts `openRules`.
struct ServerOpenRule: Decodable, Identifiable {
    let id: Int
    /// Weekdays the rule covers, 0 = Sunday … 6 = Saturday (sorted).
    let weekdays: [Int]
    let start: String
    let end: String
    let service: String?
    /// Human service name, added server v0.4.447 — older falls back to `service`.
    let serviceName: String?
    /// 1 = weekly, 2 = every other week, N = every N weeks.
    let intervalWeeks: Int?
    let individual: ServerIndividual
    let individual2: ServerIndividual?
    /// build 89 / server v0.4.621 — weekdays this staff member already has a
    /// PENDING permanent pickup request on (manager approval outstanding).
    let requestedWeekdays: [Int]?
}

/// Success payload of POST /api/recurring/:id/claim-weekday.
struct ClaimRuleResponse: Decodable {
    let ok: Bool?
    /// build 89 / server v0.4.621 — true when the pickup was recorded as a
    /// REQUEST awaiting manager approval (nothing assigned yet). `message` is
    /// the server's human line for the confirmation alert.
    let pending: Bool?
    let message: String?
    let ruleId: Int?
    let weekday: Int?
    let weekdayLabel: String?
    let assigned: Int?
    let kept: Int?
    let conflicts: Int?
    let remainingDays: [Int]?
}

struct ClockInRequest: Encodable {
    let lat: Double?
    let lng: Double?
    let accuracy: Double?
    /// Manually entered service address (GPS-unavailable fallback punch).
    let address: String?
    /// Build 87 (server v0.4.615) — the 2:1 partner named at clock-in. Sent
    /// ONLY for a 2:1 shift when someone was picked; absent = the old payload.
    /// It never clocks THEM in — it opens a "verify you're here" request.
    var secondStaffId: String? = nil
}

struct ClockOutRequest: Encodable {
    let lat: Double?
    let lng: Double?
    let accuracy: Double?
    let signature: String?
    let signatureSkipReason: String?
    /// Manually entered service address (GPS-unavailable fallback punch).
    let address: String?
}

struct ClockInResponse: Decodable {
    let visit: ServerVisitInfo
}

struct ManualTimeRequest: Encodable {
    let start: String
    let end: String
}

struct ManualTimeResponse: Decodable {
    let visit: ServerVisitInfo
    /// All created visits (one per individual for 1:2 shifts)
    let visits: [UnscheduledVisitCreated]?
}

struct ClockOutResponse: Decodable {
    let visit: ServerVisitInfo
}

struct ServerVisitRecord: Decodable {
    let id: String
    let shiftId: Int?
    let individual: ServerIndividual?
    let service: String?
    let clockIn: String?
    let clockOut: String?
    let status: String?
}

struct VisitsResponse: Decodable {
    let visits: [ServerVisitRecord]
}

// MARK: - History Visit (GET /me/visits)

struct ServerHistoryVisit: Decodable, Identifiable {
    let id: String
    let shiftId: Int?
    let individual: ServerIndividual?
    let service: String?
    /// Human service name, added server v0.4.447 — older falls back to `service`.
    let serviceName: String?
    let clockIn: String?
    let clockOut: String?
    let status: String?
    let date: String?
    let duration: Int?
    let docStatus: String?
    let hasNote: Bool?
    /// Build 119 / server v0.4.720 (Todoist 6hj3VCJQfgRFFW4q) — count of
    /// RECORDED eMAR doses documented on this visit. Older servers omit it.
    let medRecords: Int?
    /// v0.4.348 — "pending" on a staff-requested shift awaiting manager
    /// approval; absent/nil on every normal visit.
    let approvalStatus: String?
    /// Server v0.4.625 (build 90) — the row was born as a staff shift request
    /// (approval clears `approvalStatus` to nil, so this is the only way to
    /// keep an APPROVED request recognisable). Older servers omit both keys.
    let wasShiftRequest: Bool?
    /// Server v0.4.625 — ISO timestamp of the manager's approve/deny; nil
    /// while pending. Drives the 14-day "shift approved" chip window.
    let approvalDecidedAt: String?
    /// Server v0.4.604 — true while the visit is clocked in with no clock-out.
    /// Such rows are returned regardless of the 14-day window (Nick: "even if
    /// over 2 weeks … if you're clocked in still show that visit in history").
    /// Older servers omit it; the app then derives in-progress from
    /// `clockOut == nil` exactly as before.
    let stillOpen: Bool?
    /// Server v0.4.662 — parked by an assisted clock-out, waiting for the
    /// manager. No clock-out yet, but not running. Older servers omit it.
    let assistedClockOutPending: Bool?
}

struct HistoryVisitsResponse: Decodable {
    /// Build 55: rows decode INDIVIDUALLY — one malformed visit is skipped and
    /// logged, never the whole list (History rendered "No visit history yet"
    /// + "Data error" on 2026-09-02 because ONE sibling payload failed).
    let visits: [ServerHistoryVisit]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let wrapped = try c.decodeIfPresent([FailableDecodable<ServerHistoryVisit>].self, forKey: .visits) ?? []
        let dropped = wrapped.filter { $0.value == nil }.count
        if dropped > 0 {
            DiagnosticLogger.shared.logAPI("History: skipped \(dropped) undecodable visit row(s) of \(wrapped.count)")
        }
        visits = wrapped.compactMap { $0.value }
    }
    private enum CodingKeys: String, CodingKey { case visits }
}

// MARK: - Requests (GET /me/requests)

// MARK: - "Still clocked in" refusal (server v0.4.604)

/// One of the caller's OWN running visits, as named by the server's 409 when
/// a clock-in is refused because another visit is still open. Self-scoped by
/// construction on the server — never someone else's visit.
struct BlockingVisit: Decodable, Equatable {
    let id: String
    let shiftId: Int?
    let individualId: String?
    let individualName: String?
    /// Agency day, "yyyy-MM-dd".
    let date: String?
    /// "h:mm a" clock-in label on that day.
    let clockIn: String?
    let service: String?

    /// "Erik Hoover, Sep 3 10:46 AM" — what the alert says.
    var summary: String {
        var parts: [String] = []
        if let n = individualName, !n.isEmpty { parts.append(n) }
        var when: [String] = []
        if let d = date, let day = BlockingVisit.shortDay(d) { when.append(day) }
        if let t = clockIn, !t.isEmpty { when.append(t) }
        if !when.isEmpty { parts.append(when.joined(separator: " ")) }
        return parts.joined(separator: ", ")
    }

    /// "Sep 3" from "2026-09-03" (agency day; the label is date-only so the
    /// device zone cannot shift it across midnight).
    static func shortDay(_ ymd: String) -> String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: ymd) else { return nil }
        let out = DateFormatter()
        out.locale = Locale(identifier: "en_US_POSIX")
        out.timeZone = f.timeZone
        out.dateFormat = "MMM d"
        return out.string(from: d)
    }
}

/// The 409 body both clock-in routes send when the caller already has a visit
/// in progress. Every key except `error` is optional so the pre-v0.4.604 shape
/// (`{error, activeVisitId}`) still decodes.
struct ClockInRefusalBody: Decodable {
    let error: String?
    let reason: String?
    let activeVisitId: String?
    let blockingVisit: BlockingVisit?
    let blockingVisits: [BlockingVisit]?

    var isVisitInProgress: Bool {
        reason == "visit_in_progress" || (reason == nil && activeVisitId != nil)
    }
}

struct ServerException: Decodable, Identifiable {
    let id: String
    let visitId: String?
    let type: String?        // "Time-change request" or "Delete request"
    let status: String?      // "new", "in progress", "resolved"
    /// Outcome: "approved", "denied", … (server v0.4.392 emits the string).
    /// ⚠️ Older servers emitted the stored JSONB object {at, by, reason,
    /// comment} here — which failed `String?` decoding and, because
    /// JSONDecoder is all-or-nothing, blanked the ENTIRE History tab with
    /// "Data error" the moment a staff member had one resolved request
    /// (Nick, 2026-09-02 14:46, after his delete request was approved).
    /// Decoded as string OR object; the object's `reason` prose is mapped
    /// to the outcome. Never throws for this key.
    let resolution: String?
    let detail: String?
    let date: String?
    /// Server v0.4.625 (build 90) — ISO of the decision (resolution.at), nil
    /// while the request is still open. Older servers omit it.
    let decidedAt: String?
    /// Server v0.4.625 — the shift a 'Shift request' row was for, joined from
    /// the visit even after a denial soft-deleted it. nil on other types, on
    /// older servers, or if the object fails to decode (never fatal).
    let shiftRequest: ShiftRequestSummary?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        visitId = try? c.decodeIfPresent(String.self, forKey: .visitId)
        type = try? c.decodeIfPresent(String.self, forKey: .type)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        detail = try? c.decodeIfPresent(String.self, forKey: .detail)
        date = try? c.decodeIfPresent(String.self, forKey: .date)
        decidedAt = (try? c.decodeIfPresent(String.self, forKey: .decidedAt)) ?? nil
        shiftRequest = (try? c.decodeIfPresent(ShiftRequestSummary.self, forKey: .shiftRequest)) ?? nil
        if let s = try? c.decodeIfPresent(String.self, forKey: .resolution) {
            resolution = s
        } else if let obj = try? c.decodeIfPresent(ResolutionDetail.self, forKey: .resolution) {
            resolution = ServerException.outcome(fromReason: obj.reason)
        } else {
            resolution = nil
        }
    }

    /// Same mapping as the server's `requestOutcome` (api.js): the stored
    /// reason prose is "Request approved" / "Request denied — returned to
    /// staff" / "Delete request approved — visit voided".
    static func outcome(fromReason reason: String?) -> String? {
        guard let r = reason?.lowercased() else { return "resolved" }
        if r.contains("denied") { return "denied" }
        if r.contains("approved") { return "approved" }
        return "resolved"
    }

    private struct ResolutionDetail: Decodable {
        let reason: String?
        let by: String?
        let at: String?
        let comment: String?
    }
    private enum CodingKeys: String, CodingKey { case id, visitId, type, status, resolution, detail, date, decidedAt, shiftRequest }
}

/// Server v0.4.625 — `shiftRequest` on a GET /me/requests row of type
/// 'Shift request'. Every field optional: the visit row may be gone.
struct ShiftRequestSummary: Decodable {
    let visitId: String?
    let date: String?
    let clientId: String?
    let clientName: String?
    let service: String?
    let serviceName: String?
    let clockIn: String?
    let clockOut: String?
    /// "pending" | "approved" | "denied"
    let outcome: String?
    let requestReason: String?
    let denialReason: String?
    let decidedBy: String?
    let decidedAt: String?
}

struct RequestsResponse: Decodable {
    let requests: [ServerException]?
    let exceptions: [ServerException]?

    var items: [ServerException] {
        requests ?? exceptions ?? []
    }

    /// Build 55: per-row failable decoding — a malformed request row is
    /// skipped and logged; the list (and History, which awaits it) survives.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func rows(_ key: CodingKeys) -> [ServerException]? {
            guard let wrapped = try? c.decodeIfPresent([FailableDecodable<ServerException>].self, forKey: key) else { return nil }
            let dropped = wrapped.filter { $0.value == nil }.count
            if dropped > 0 {
                DiagnosticLogger.shared.logAPI("Requests: skipped \(dropped) undecodable row(s) of \(wrapped.count)")
            }
            return wrapped.compactMap { $0.value }
        }
        requests = rows(.requests)
        exceptions = rows(.exceptions)
    }
    private enum CodingKeys: String, CodingKey { case requests, exceptions }
}

// MARK: - Note response

struct NoteResponse: Decodable {
    let ok: Bool?
    let docStatus: String?
}

// MARK: - Structured Documentation

/// Wrapper that swallows per-element decode failures so one malformed item
/// never kills an entire array (`[FailableDecodable<T>]` + compactMap).
struct FailableDecodable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// Decode a JSON value that the server may emit as either a single string or
/// an array of strings (legacy records store e.g. `diagnosis` as one string).
private func decodeStringOrArray<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [String]? {
    if let arr = try? c.decodeIfPresent([String].self, forKey: key) { return arr }
    if let arr = try? c.decodeIfPresent([FailableDecodable<String>].self, forKey: key) {
        return arr.compactMap { $0.value }
    }
    if let str = try? c.decodeIfPresent(String.self, forKey: key) {
        let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? [] : [trimmed]
    }
    return nil
}

struct ServerOutcome: Decodable, Identifiable {
    let id: Int
    let title: String
    let goal: String?
    let status: String?
    /// build 91 / server v0.4.636 — additive, every key optional (`try?`):
    /// `group` "service" | "shared", `summaryMode` "with_summary" |
    /// "data_only", `sourceService` / `sourceServiceName` for shared
    /// outcomes. An older server omits them → today's behaviour.
    let group: String?
    let summaryMode: String?
    let sourceService: String?
    let sourceServiceName: String?
    /// build 116 / server v0.4.703 — per-outcome "how to fill out the
    /// summary" guidance. Visual only (never sent back, never printed).
    /// Optional + `try?`: an older server omits it → nil → no box.
    let instructions: String?
    var isDataOnly: Bool { summaryMode == "data_only" }

    enum CodingKeys: String, CodingKey {
        case id, title, goal, status
        case text          // some endpoints emit the outcome text as "text"
        case description   // dashboard stores the goal detail as "description"
        case group, summaryMode, sourceService, sourceServiceName
        case instructions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // id: tolerate a numeric string
        if let i = try? c.decode(Int.self, forKey: .id) {
            id = i
        } else if let s = try? c.decode(String.self, forKey: .id), let i = Int(s) {
            id = i
        } else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Outcome id missing or not an integer")
        }
        // title: fall back to "text" if "title" is absent/null
        let titleVal = ((try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil)
            ?? ((try? c.decodeIfPresent(String.self, forKey: .text)) ?? nil)
        title = titleVal?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        goal = ((try? c.decodeIfPresent(String.self, forKey: .goal)) ?? nil)
            ?? ((try? c.decodeIfPresent(String.self, forKey: .description)) ?? nil)
        status = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? nil
        group = (try? c.decodeIfPresent(String.self, forKey: .group)) ?? nil
        summaryMode = (try? c.decodeIfPresent(String.self, forKey: .summaryMode)) ?? nil
        sourceService = (try? c.decodeIfPresent(String.self, forKey: .sourceService)) ?? nil
        sourceServiceName = (try? c.decodeIfPresent(String.self, forKey: .sourceServiceName)) ?? nil
        let instr = ((try? c.decodeIfPresent(String.self, forKey: .instructions)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        instructions = (instr?.isEmpty ?? true) ? nil : instr
    }
}

struct ServerHealthInfo: Decodable {
    let allergies: [String]?
    let safetyAlerts: [String]?
    let protocols: [String]?
    let diagnosis: [String]?
    let healthNotes: String?
    let communicationUnderstood: String?
    let adaptiveEquipment: String?
    let supervisionLevel: String?

    enum CodingKeys: String, CodingKey {
        case allergies, safetyAlerts, protocols, diagnosis
        case healthNotes, communicationUnderstood, adaptiveEquipment, supervisionLevel
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // These fields vary between string and [String] depending on how the
        // client record was entered — accept both.
        allergies = decodeStringOrArray(c, .allergies)
        safetyAlerts = decodeStringOrArray(c, .safetyAlerts)
        protocols = decodeStringOrArray(c, .protocols)
        diagnosis = decodeStringOrArray(c, .diagnosis)
        healthNotes = (try? c.decodeIfPresent(String.self, forKey: .healthNotes)) ?? nil
        communicationUnderstood = (try? c.decodeIfPresent(String.self, forKey: .communicationUnderstood)) ?? nil
        adaptiveEquipment = (try? c.decodeIfPresent(String.self, forKey: .adaptiveEquipment)) ?? nil
        supervisionLevel = (try? c.decodeIfPresent(String.self, forKey: .supervisionLevel)) ?? nil
    }
}

struct ServerOutcomeEntry: Decodable {
    let outcomeId: Int?
    let title: String?
    // v0.4.152 shape — three counts + N/A.
    let prompts: Int?
    let successes: Int?
    let opportunities: Int?
    let na: Bool?
    // Legacy shape — notes submitted before v0.4.152 still carry these.
    let promptLevel: String?
    let frequency: Int?
    let narrative: String?
}

struct ServerExistingNote: Decodable {
    let type: String?
    let outcomes: [ServerOutcomeEntry]?
    let additionalComments: String?
    let submittedAt: String?
    let submittedBy: String?
    // Legacy flat note fields
    let comments: String?
    let goals: [String]?
    /// Transport review question answer (legacy bool — new notes carry the
    /// same info inside questionAnswers)
    let transportReviewedGoals: Bool?
    /// Previously submitted answers to server-configured visit questions.
    let questionAnswers: [ServerQuestionAnswer]?

    enum CodingKeys: String, CodingKey {
        case type, outcomes, additionalComments, submittedAt, submittedBy
        case comments, goals, transportReviewedGoals, questionAnswers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? nil
        // Per-element lenient decode — one malformed entry doesn't kill the note
        if let raw = try? c.decodeIfPresent([FailableDecodable<ServerOutcomeEntry>].self, forKey: .outcomes) {
            outcomes = raw.compactMap { $0.value }
        } else {
            outcomes = nil
        }
        additionalComments = (try? c.decodeIfPresent(String.self, forKey: .additionalComments)) ?? nil
        submittedAt = (try? c.decodeIfPresent(String.self, forKey: .submittedAt)) ?? nil
        submittedBy = (try? c.decodeIfPresent(String.self, forKey: .submittedBy)) ?? nil
        comments = (try? c.decodeIfPresent(String.self, forKey: .comments)) ?? nil
        goals = decodeStringOrArray(c, .goals)
        transportReviewedGoals = (try? c.decodeIfPresent(Bool.self, forKey: .transportReviewedGoals)) ?? nil
        // Per-element lenient decode — one malformed answer doesn't kill prefill
        if let raw = try? c.decodeIfPresent([FailableDecodable<ServerQuestionAnswer>].self, forKey: .questionAnswers) {
            questionAnswers = raw.compactMap { $0.value }
        } else {
            questionAnswers = nil
        }
    }
}

/// A server-configured visit documentation question (service/department/
/// individual scoped, managed in the dashboard).
///
/// Wire contract (stable): all fields always present. `options` is empty for
/// text questions. `defaultValue` is a plain string for radio/text and a
/// JSON-ENCODED ARRAY STRING for checkbox (e.g. "[\"A\",\"B\"]") — or null.
/// Decoding is defensive anyway: int-or-string id, unknown type falls back to
/// "text", and a malformed element is dropped via FailableDecodable upstream.
struct ServerDocQuestion: Decodable, Identifiable {
    let id: Int
    let scope: String        // "service" | "department" | "individual"
    let text: String
    let type: String         // "radio" | "checkbox" | "text"
    let options: [String]
    let defaultValue: String?
    let required: Bool
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case id, scope, text, type, options, defaultValue, required, sortOrder
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // id: tolerate a numeric string
        if let i = try? c.decode(Int.self, forKey: .id) {
            id = i
        } else if let s = try? c.decode(String.self, forKey: .id), let i = Int(s) {
            id = i
        } else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Question id missing or not an integer")
        }
        let textVal = (((try? c.decodeIfPresent(String.self, forKey: .text)) ?? nil) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textVal.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .text, in: c, debugDescription: "Question text missing or empty")
        }
        text = textVal
        scope = ((try? c.decodeIfPresent(String.self, forKey: .scope)) ?? nil) ?? "service"
        let t = ((try? c.decodeIfPresent(String.self, forKey: .type)) ?? nil) ?? "text"
        type = ["radio", "checkbox", "text"].contains(t) ? t : "text"
        options = decodeStringOrArray(c, .options) ?? []
        defaultValue = (try? c.decodeIfPresent(String.self, forKey: .defaultValue)) ?? nil
        required = ((try? c.decodeIfPresent(Bool.self, forKey: .required)) ?? nil) ?? true
        sortOrder = ((try? c.decodeIfPresent(Int.self, forKey: .sortOrder)) ?? nil)
            ?? Int((((try? c.decodeIfPresent(String.self, forKey: .sortOrder)) ?? nil) ?? "")) ?? 0
    }
}

/// A previously submitted question answer from existingNote.questionAnswers.
/// Used for prefill (a saved answer wins over the question's defaultValue).
struct ServerQuestionAnswer: Decodable {
    let questionId: Int
    let scope: String?
    let question: String?
    let type: String?
    let answer: String

    enum CodingKeys: String, CodingKey {
        case questionId, scope, question, type, answer
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // questionId: tolerate a numeric string
        if let i = try? c.decode(Int.self, forKey: .questionId) {
            questionId = i
        } else if let s = try? c.decode(String.self, forKey: .questionId), let i = Int(s) {
            questionId = i
        } else {
            throw DecodingError.dataCorruptedError(forKey: .questionId, in: c, debugDescription: "questionId missing or not an integer")
        }
        scope = (try? c.decodeIfPresent(String.self, forKey: .scope)) ?? nil
        question = (try? c.decodeIfPresent(String.self, forKey: .question)) ?? nil
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? nil
        answer = ((try? c.decodeIfPresent(String.self, forKey: .answer)) ?? nil) ?? ""
    }
}

// MARK: - Service Location (CMS Place of Service) — build 28 / server v0.4.241+

/// One allowed service-location option for this visit (already scoped to the
/// individual's departments by the server — the picker can never offer a value
/// the submit validator would refuse).
struct ServerServiceLocationOption: Decodable, Identifiable {
    let code: String
    let label: String
    let posCode: String?
    var id: String { code }

    enum CodingKeys: String, CodingKey { case code, label, posCode }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = (try? c.decode(String.self, forKey: .code)) ?? ""
        label = ((try? c.decodeIfPresent(String.self, forKey: .label)) ?? nil) ?? code
        posCode = (try? c.decodeIfPresent(String.self, forKey: .posCode)) ?? nil
    }
}

/// The visit's resolved Service Location payload from the documentation
/// template. `locked` means the service code pins the location — render a
/// static label and send nothing the staff can change.
struct ServerServiceLocation: Decodable {
    let locked: Bool?
    let selected: String?
    let autoApplied: String?
    let lockedByService: String?
    let required: Bool?
    let options: [ServerServiceLocationOption]?

    enum CodingKeys: String, CodingKey {
        case locked, selected, autoApplied, lockedByService, required, options
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        locked = (try? c.decodeIfPresent(Bool.self, forKey: .locked)) ?? nil
        selected = (try? c.decodeIfPresent(String.self, forKey: .selected)) ?? nil
        autoApplied = (try? c.decodeIfPresent(String.self, forKey: .autoApplied)) ?? nil
        lockedByService = (try? c.decodeIfPresent(String.self, forKey: .lockedByService)) ?? nil
        required = (try? c.decodeIfPresent(Bool.self, forKey: .required)) ?? nil
        if let raw = try? c.decodeIfPresent([FailableDecodable<ServerServiceLocationOption>].self, forKey: .options) {
            options = raw.compactMap { $0.value }.filter { !$0.code.isEmpty }
        } else {
            options = nil
        }
    }
}

struct DocumentationTemplateResponse: Decodable {
    let visitId: String?
    let outcomes: [ServerOutcome]?
    let healthInfo: ServerHealthInfo?
    let existingNote: ServerExistingNote?
    let aiAssistEnabled: Bool?
    /// ✨ AI Review per-field rewrite (server v0.4.458 — Settings → AI toggle).
    /// nil on older servers → treated as OFF.
    let noteRewriteEnabled: Bool?
    let signatureCaptured: Bool?
    /// Server-configured visit questions (pre-filtered + pre-sorted for this visit).
    let questions: [ServerDocQuestion]?
    /// Where the service was delivered (CMS Place of Service) — nil on older
    /// servers or when no location types are configured.
    let serviceLocation: ServerServiceLocation?
    /// 🖊 Staff signature attestation (server v0.4.537, ODP requirement).
    /// Nick: "Staff MUST sign off to submit documentation... you must include
    /// their credentials right now is the user role (masked if applicable)."
    ///
    /// The WORDING and the CREDENTIAL both come from the server and are never
    /// hard-coded here: the text displayed must provably be the text stored,
    /// and the credential is already masked server-side. nil on an older
    /// server → the sign-off card is hidden and the app behaves as before.
    let staffAttestationRequired: Bool?
    let staffAttestationText: String?
    let staffAttestationTextVersion: String?
    let staffAttestationCredential: String?
    let staffAttestationSignerName: String?
    /// Any EXISTING signature already on this visit (edit case).
    let staffAttestation: ServerStaffAttestation?
    /// Build 90 / server v0.4.623 — unsigned mandatory documents the OWNER
    /// still owes for this visit's individual. A prompt above the form, never
    /// a gate. nil on older servers → nothing renders.
    let pendingAcknowledgements: [ServerPendingAcknowledgement]?

    enum CodingKeys: String, CodingKey {
        case visitId, outcomes, healthInfo, existingNote, aiAssistEnabled, noteRewriteEnabled, signatureCaptured, questions, serviceLocation
        case staffAttestationRequired, staffAttestationText, staffAttestationTextVersion
        case staffAttestationCredential, staffAttestationSignerName, staffAttestation
        case pendingAcknowledgements
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        visitId = (try? c.decodeIfPresent(String.self, forKey: .visitId)) ?? nil
        // Per-element lenient decode — a single malformed outcome is dropped
        // instead of failing the whole template ("Data error" bug).
        if let raw = try? c.decodeIfPresent([FailableDecodable<ServerOutcome>].self, forKey: .outcomes) {
            outcomes = raw.compactMap { $0.value }
        } else {
            outcomes = nil
        }
        // Health info / existing note are best-effort: server data shapes vary
        // (legacy notes can be plain strings) and must never block the form.
        healthInfo = (try? c.decodeIfPresent(ServerHealthInfo.self, forKey: .healthInfo)) ?? nil
        existingNote = (try? c.decodeIfPresent(ServerExistingNote.self, forKey: .existingNote)) ?? nil
        aiAssistEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .aiAssistEnabled)) ?? nil
        noteRewriteEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .noteRewriteEnabled)) ?? nil
        signatureCaptured = (try? c.decodeIfPresent(Bool.self, forKey: .signatureCaptured)) ?? nil
        // Per-element lenient decode — one malformed question never kills the form.
        if let raw = try? c.decodeIfPresent([FailableDecodable<ServerDocQuestion>].self, forKey: .questions) {
            questions = raw.compactMap { $0.value }
        } else {
            questions = nil
        }
        // Best-effort: a malformed serviceLocation must never block the form.
        serviceLocation = (try? c.decodeIfPresent(ServerServiceLocation.self, forKey: .serviceLocation)) ?? nil
        // v0.4.537 — all best-effort. A malformed attestation block must never
        // block the form from LOADING; the server still refuses an unsigned
        // POST, so the failure mode is a clear server message, not a silent
        // bypass.
        staffAttestationRequired = (try? c.decodeIfPresent(Bool.self, forKey: .staffAttestationRequired)) ?? nil
        staffAttestationText = (try? c.decodeIfPresent(String.self, forKey: .staffAttestationText)) ?? nil
        staffAttestationTextVersion = (try? c.decodeIfPresent(String.self, forKey: .staffAttestationTextVersion)) ?? nil
        staffAttestationCredential = (try? c.decodeIfPresent(String.self, forKey: .staffAttestationCredential)) ?? nil
        staffAttestationSignerName = (try? c.decodeIfPresent(String.self, forKey: .staffAttestationSignerName)) ?? nil
        staffAttestation = (try? c.decodeIfPresent(ServerStaffAttestation.self, forKey: .staffAttestation)) ?? nil
        // Best-effort, per-element lenient: one malformed row is dropped and
        // the form still loads (a prompt must never block documentation).
        if let raw = try? c.decodeIfPresent([FailableDecodable<ServerPendingAcknowledgement>].self, forKey: .pendingAcknowledgements) {
            pendingAcknowledgements = raw.compactMap { $0.value }
        } else {
            pendingAcknowledgements = nil
        }
    }
}

/// A FROZEN staff signature already stored on a visit (server v0.4.537).
/// Rendered exactly as the server sent it — the app never re-derives the
/// signer's name or credential from the logged-in user, because a signature is
/// a point-in-time record of who signed under what credential.
struct ServerStaffAttestation: Decodable {
    let signerName: String?
    let credential: String?
    let signedAt: String?
    let text: String?
    let textVersion: String?
    let channel: String?
    let signedByActor: String?
}

struct DocumentationSubmitResponse: Decodable {
    let ok: Bool?
    let docStatus: String?
}

// MARK: - Non-billable

struct NonBillableEntry: Decodable, Identifiable {
    let id: Int?
    let date: String?
    let category: String?
    let minutes: Int?
    let note: String?
    let createdAt: String?
}

struct NonBillableListResponse: Decodable {
    let entries: [NonBillableEntry]?
}

struct NonBillableCreateResponse: Decodable {
    let id: Int?
    let ok: Bool?
}

// MARK: - Time fix / delete request responses

struct ExceptionResponse: Decodable {
    let ok: Bool?
    let exceptionId: String?
}

/// Build 102 — the answer to POST /visits/:id/delete-request.
///
/// Two shapes, one route, decided by the SERVER (evv-poc v0.4.656):
/// - clocked-OUT visit → `{ ok: true, exceptionId }` — the classic request
///   ladder: a supervisor decides, the visit stays on the record meanwhile.
/// - still-RUNNING visit → `{ ok: true, deleted: true, message }` — the
///   visit is gone NOW, no approval wait (Nick, 2026-09-23: "nope a delete
///   is a delete. But show a delete message.").
/// Every field is optional so an OLDER server (no `deleted` key) still
/// decodes and falls through to the request path.
struct DeleteVisitResponse: Decodable {
    let ok: Bool?
    let exceptionId: String?
    let deleted: Bool?
    let message: String?

    /// True only when the server says it actually deleted the visit.
    var wasDeletedImmediately: Bool { deleted == true }
}

// MARK: - Individuals (for unscheduled visit selection)

struct ServerIndividualOption: Codable, Identifiable {
    let id: String
    let name: String
    let services: [String]?
    let serviceCodes: [String]?
    /// Services (descriptions + codes) that do NOT require live EVV punches
    /// — these use manual time entry instead of clock in/out.
    let nonEvvServices: [String]?
    /// Build 80 (server v0.4.579 `consultServices`) — services on this
    /// individual's active authorizations that may be delivered EITHER in
    /// person (clock in/out) OR as a consult (typed times). The server decides
    /// (per-service "Allow consult delivery" opt-in); the phone only asks the
    /// question. Deliberately a SEPARATE list from `nonEvvServices`: a consult-
    /// capable service still punches when delivered in person. Optional so a
    /// server that predates the key decodes as "no consult anywhere".
    let consultServices: [String]?
    /// Build 87 (server v0.4.615 `twoToOneServices`) — services on this
    /// individual's active authorizations staffed 2:1. The unscheduled sheet
    /// shows the "Second staff member" picker ONLY for these; the server
    /// re-checks the ratio on the POST (400 second_staff_not_allowed).
    let twoToOneServices: [String]?
}

struct IndividualsResponse: Decodable {
    let individuals: [ServerIndividualOption]
}

// MARK: - Shift request (staff-requested shift, server v0.4.348)

struct ShiftRequestBody: Encodable {
    let clientId: String
    let service: String
    let date: String        // YYYY-MM-DD, ≤14 days back, never future
    let startTime: String   // "h:mm a"
    let endTime: String
    let reason: String?
    /// Build 71 (server v0.4.505) — "I worked this shift" from a MISSED SHIFT
    /// row: the id of the scheduled shift that was never started. The server
    /// links the pending visit to THAT shift (instead of minting a new
    /// origin='request' shift), so an approved visit covers the missed row and
    /// it leaves the list by itself. nil = an ordinary request (unchanged).
    let shiftId: Int?
}

// MARK: - Missed shifts (server v0.4.505, build 71)

/// Build 79 (server v0.4.594) — the reason on file for a missed row, in ONE
/// shape for both kinds. Nick, #evv 2026-09-21: "When I saved a reason, it
/// disappeared from the iOS. I don't want that to happen. Similar to the
/// dashboard I just want it to say missed and the reason and not just
/// disappear." `outcome` is "reason" (staff recorded why) or "not_worked" (a
/// manager marked the shift not worked); `by` is whoever recorded it.
struct MissedResolution: Decodable, Equatable {
    let outcome: String?
    let reason: String?
    let comment: String?
    let by: String?
    let at: String?

    /// "Staff no-show" — the label History prints after "Missed —".
    var reasonText: String { reason ?? (outcome == "not_worked" ? "Shift not worked" : "Reason recorded") }
}

/// One scheduled shift of MINE that was never started (GET /api/me/missed-shifts).
/// Derived server-side from the same builders the web renders. `missedShifts`
/// holds the rows that still OWE a reason (the Today card / To-Do meaning);
/// build 79 also reads `missedShiftsReasoned` — the rows whose reason is
/// already on file — so History keeps showing them, marked missed, with the
/// reason (dashboard parity). A visit covering the shift clears both.
/// Manual-time services and daily-visit rows never appear here by construction.
struct MissedShiftItem: Decodable, Identifiable {
    let key: String
    let shiftId: Int
    let staffId: String?
    let date: String            // YYYY-MM-DD (agency day)
    let start: String?          // "h:mm a"
    let end: String?
    let clientId: String?
    let clientName: String?
    let service: String?        // service CODE (what the shift-request POST wants)
    let serviceName: String?    // description — what the card shows
    let lateMinutes: Int?
    /// Whether "I worked this shift" is offered: the role has canRequestShift
    /// AND the shift date is inside the role's shiftRequestMaxDays window.
    /// Older rows can only take a reason.
    let canRequest: Bool?
    let requestMinDate: String?
    /// Build 79 (server v0.4.594) — state. Older servers send neither key:
    /// `needsReason` nil reads as "owes" (the only rows they ever sent).
    let needsReason: Bool?
    let resolution: MissedResolution?
    /// "Change reason" is offered (server: never_started + a recorded reason).
    let canChangeReason: Bool?
    var id: String { key }
    var offersRequest: Bool { canRequest == true }
    /// A reason is on file — render neutral, with the reason, not as an alert.
    var isReasoned: Bool { resolution != nil && needsReason != true }
    var offersChangeReason: Bool { canChangeReason == true }

    /// The row as it looks the instant a reason has just been saved from this
    /// phone, before the server's refresh confirms it. Same identity, same
    /// times; only the state fields change.
    func reasoned(reason: String, comment: String?, by: String) -> MissedShiftItem {
        MissedShiftItem(key: key, shiftId: shiftId, staffId: staffId, date: date, start: start, end: end,
                        clientId: clientId, clientName: clientName, service: service, serviceName: serviceName,
                        lateMinutes: lateMinutes, canRequest: false, requestMinDate: requestMinDate,
                        needsReason: false,
                        resolution: MissedResolution(outcome: "reason", reason: reason, comment: comment, by: by, at: nil),
                        canChangeReason: true)
    }
}

// MARK: - Missed DAYS (📅) (server v0.4.569, Todoist 6hWwwJ8Jr64937GH)

/// One DAY on which a "require daily visit" service had no visit of any kind,
/// for an individual + service this staff member serves
/// (GET /api/me/missed-shifts → `missedDaily`).
///
/// 🔑 A SEPARATE TYPE, AND A SEPARATE ARRAY ON THE WIRE, ON PURPOSE. A daily
///    row is keyed individual × service × DAY and frequently has NO shift, so
///    it cannot be a `MissedShiftItem` — that type's `shiftId` is a
///    non-optional Int. Folding these into `missedShifts` would make the
///    whole response fail to decode on build 75 and earlier, taking the
///    working missed-SHIFT card down with it (the v0.4.392 contract-break
///    lesson). Swift ignores unknown keys, so older builds are unaffected.
///
/// 🔑 THE SERVER SENDS THE ACTIONS; THIS APP NEVER GUESSES. `canCreateVisit` /
///    `createMode` come from the same builder the dashboard uses, so there is
///    deliberately NO service-type list anywhere in this app.
struct MissedDailyItem: Decodable, Identifiable {
    let key: String             // "<clientId>|<service>|<date>"
    let clientId: String
    let clientName: String?
    let service: String?        // service CODE (what the create POST wants)
    let serviceName: String?    // description — what the row shows
    let date: String            // YYYY-MM-DD (agency day)
    let daysAgo: Int?
    /// Context only: a shift may or may not exist on the day. The day is
    /// required either way — the obligation is the AUTHORIZATION's.
    let start: String?
    let end: String?
    /// May this staff member record a reason? (server: canResolveOwnMissedShift)
    let canRecordReason: Bool?
    /// May they create the visit right now? Only ever true for a manual-time
    /// service inside their backdate window.
    let canCreateVisit: Bool?
    /// "direct" = create the visit immediately (manual-time service).
    /// "request" = it needs the request/approval path instead.
    let createMode: String?
    /// Why create is withheld (outside the entry window, etc.) — shown as-is.
    let createBlockedReason: String?
    let manualService: Bool?
    /// Build 79 (server v0.4.594) — state. nil on an older server = owes.
    let needsReason: Bool?
    let resolution: MissedResolution?
    /// "Change reason" replaces "Record reason" on a reasoned row.
    let canChangeReason: Bool?

    var id: String { key }
    var offersCreate: Bool { canCreateVisit == true }
    var offersReason: Bool { canRecordReason == true }
    var isDirectCreate: Bool { (createMode ?? "request") == "direct" }
    /// A reason is on file — render neutral, with the reason, not as an alert.
    var isReasoned: Bool { resolution != nil && needsReason != true }
    var offersChangeReason: Bool { canChangeReason == true }

    /// The row as it looks the instant a reason has just been saved from this
    /// phone, before the server's refresh confirms it.
    func reasoned(reason: String, comment: String?, by: String) -> MissedDailyItem {
        MissedDailyItem(key: key, clientId: clientId, clientName: clientName, service: service, serviceName: serviceName,
                        date: date, daysAgo: daysAgo, start: start, end: end,
                        canRecordReason: canRecordReason, canCreateVisit: canCreateVisit, createMode: createMode,
                        createBlockedReason: createBlockedReason, manualService: manualService,
                        needsReason: false,
                        resolution: MissedResolution(outcome: "reason", reason: reason, comment: comment, by: by, at: nil),
                        canChangeReason: canRecordReason)
    }
}

struct MissedDailyResolveBody: Encodable {
    let clientId: String
    let service: String
    let date: String
    let reason: String
    let comment: String?
}

struct MissedDailyResolveResponse: Decodable {
    let ok: Bool
    let clientId: String?
    let service: String?
    let date: String?
    let reason: String?
}

struct MissedShiftsResponse: Decodable {
    let missedShifts: [MissedShiftItem]
    /// v0.4.569 — missed DAYS. Optional so the app keeps decoding against an
    /// older server that does not send the key at all.
    let missedDaily: [MissedDailyItem]?
    /// v0.4.594 (build 79) — rows whose reason is already ON FILE, both kinds.
    /// Optional: an older server omits them and History simply shows only the
    /// owing rows, as before. Separate arrays so builds ≤ 78 never see a
    /// reasoned shift in their Today "owes a reason" card.
    let missedShiftsReasoned: [MissedShiftItem]?
    let missedDailyReasoned: [MissedDailyItem]?
    /// The ONE reason vocabulary (db.NOT_WORKED_REASONS) — shared with the web
    /// dialog so the lists cannot drift. "Other" requires a comment.
    let reasons: [String]
    let requiredFrom: String?
    let shiftRequestMaxDays: Int?
    /// v0.4.569 — the role's backdate window, for messaging only (the server
    /// already applied it to `canCreateVisit`).
    let manualBackdateMaxDays: Int?
}

struct MissedShiftResolveBody: Encodable {
    let reason: String
    let comment: String?
}

struct MissedShiftResolveResponse: Decodable {
    let ok: Bool
    let shiftId: Int?
    let reason: String?
}

struct ShiftRequestVisitInfo: Decodable {
    let id: String
    let clockIn: String?
    let clockOut: String?
    let date: String?
    let approvalStatus: String?
}

struct ShiftRequestResponse: Decodable {
    let visit: ShiftRequestVisitInfo
}

// MARK: - Unscheduled visit creation

struct UnscheduledVisitRequest: Encodable {
    let clientIds: [String]?
    let service: String?
    let lat: Double?
    let lng: Double?
    let accuracy: Double?
    /// Manually entered service address (GPS-unavailable fallback punch).
    let address: String?
    let unlistedName: String?
    /// Manual time entry (non-EVV services): "H:MM AM/PM" strings
    let startTime: String?
    let endTime: String?
    /// Build 62 — the day the time was worked, "YYYY-MM-DD". OPTIONAL and
    /// only ever sent with a manual entry: the server has accepted it since
    /// v0.4.201 and reads a MISSING key as today, which is why every shipped
    /// build keeps working unchanged. Live clock-ins never send it (a punch is
    /// always "now"). `resolveManualDate` re-checks the bounds server-side.
    let date: String?
    /// Build 80 — "in_person" | "consult". Sent ONLY when the service is
    /// consult-capable and the staff member answered the prompt; absent means
    /// in person (the server's default, unchanged for every older build). A
    /// consult on a service that has not opted in is REFUSED server-side
    /// (400 consult_not_allowed) — the POST is the control, not this field.
    let deliveryMode: String?
    /// Build 87 (server v0.4.615) — 2:1 partner named at an unscheduled
    /// clock-in (Nick's Dustin Sackett / W7068 case). Absent for every other
    /// service; the server refuses it on a 1:1 (400) and on typed times.
    var secondStaffId: String? = nil
}

struct UnscheduledVisitCreated: Decodable {
    let id: String
    let clientId: String?
    let clockIn: String
}

struct UnscheduledVisitResponse: Decodable {
    let shift: ServerShift?
    let visit: ServerVisitInfo
    /// All created visits (one per individual for 1:2 unscheduled)
    let visits: [UnscheduledVisitCreated]?
}

struct APIErrorResponse: Decodable {
    let error: String
}

// MARK: - Group home wire shapes (server v0.4.708, epic 6hhHw5PWcCV3pM9q)

struct HomeResident: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let away: Bool?
}

struct HomeInfo: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let label: String?
    let residents: [HomeResident]
    /// v0.4.807: roles this home allows at clock-in (`["main","assist"]` or
    /// `["main","assist","floater"]`). nil on older servers → fall back to the
    /// global `HomesResponse.roles`.
    let roles: [String]?
}

/// One of MY scheduled home shifts (today → +7 days). The server only returns
/// these for staff whose department may clock in to the home (CLA) — non-CLA
/// staff get an empty list, so the app never does department logic itself.
struct HomeScheduledShift: Decodable, Identifiable, Hashable {
    let id: Int
    let homeId: String
    let homeName: String?
    let shiftDate: String?     // "YYYY-MM-DD"
    let startAt: String?       // ISO
    let endAt: String?         // ISO
    let startHm: String?       // "HH:mm"
    let endHm: String?
    let dayLabel: String?      // "Today", "Tomorrow", "Thu 11/13"
    let timeLabel: String?     // "7:00 AM – 3:00 PM"
    let role: String?
    let roleLabel: String?
    let clientId: String?
    let clientName: String?
    let state: String?         // scheduled | in_progress | done

    var isScheduled: Bool { (state ?? "scheduled") == "scheduled" }
    var isInProgress: Bool { state == "in_progress" }
    var isDone: Bool { state == "done" }
    var isToday: Bool {
        guard let d = shiftDate else { return false }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = .current
        return f.string(from: Date()) == d
    }
    var roleText: String { roleLabel ?? (role?.capitalized ?? "") }
}

/// One staff member on the home's clock right now.
struct HomeRosterEntry: Decodable, Identifiable, Hashable {
    let id: Int            // punch id
    let staffId: String
    let staffName: String
    let clockIn: String?
    let clockInLabel: String?
    let role: String
    let roleLabel: String?
    let clientId: String?
    let clientName: String?
}

/// Card 3's green/red summary. Absent (nil) until that lane ships → roster
/// renders without a staffing badge rather than guessing.
struct HomeStaffing: Decodable, Hashable {
    let required: Int?
    let onClock: Int?
    let ok: Bool?
    let short: Int?
    let reasons: [String]?  // v0.4.807: plain-English "why short" (e.g. "Alex needs a Main")
    let error: String?     // "staffing_unavailable" → show grey, never a guessed green
}

struct HomePunchNote: Decodable, Identifiable, Hashable {
    let id: Int
    let clientId: String?
    let clientName: String?
    let body: String
    let updatedAt: String?
    /// Build 121 — visit-question answers snapshotted with the note (server
    /// v0.4.736+, same shape as visits.questionAnswers). Older servers omit
    /// the key; malformed elements are dropped, never fatal.
    let questionAnswers: [HomeNoteAnswer]

    enum CodingKeys: String, CodingKey { case id, clientId, clientName, body, updatedAt, questionAnswers }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        clientId = try c.decodeIfPresent(String.self, forKey: .clientId)
        clientName = try c.decodeIfPresent(String.self, forKey: .clientName)
        body = (try c.decodeIfPresent(String.self, forKey: .body)) ?? ""
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
        let wrapped = (try? c.decodeIfPresent([FailableDecodable<HomeNoteAnswer>].self, forKey: .questionAnswers)) ?? nil
        questionAnswers = (wrapped ?? []).compactMap { $0.value }
    }
}

/// One stored visit-question answer on a home shift note. Only questionId and
/// answer are decoded (the snapshotted question text/type is ignored here).
/// The answer is normally a string (checkbox answers are JSON-encoded array
/// strings — same as visits); a non-string value is re-encoded to its JSON
/// text rather than silently blanked.
struct HomeNoteAnswer: Decodable, Hashable {
    let questionId: Int
    let answer: String

    enum CodingKeys: String, CodingKey { case questionId, answer }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let i = try? c.decode(Int.self, forKey: .questionId) {
            questionId = i
        } else if let s = try? c.decode(String.self, forKey: .questionId), let i = Int(s) {
            questionId = i
        } else {
            throw DecodingError.dataCorruptedError(forKey: .questionId, in: c, debugDescription: "questionId missing or not an integer")
        }
        if !c.contains(.answer) || (try? c.decodeNil(forKey: .answer)) == true {
            answer = ""
        } else if let s = try? c.decode(String.self, forKey: .answer) {
            answer = s
        } else if let arr = try? c.decode([String].self, forKey: .answer),
                  let data = try? JSONEncoder().encode(arr), let s = String(data: data, encoding: .utf8) {
            answer = s
        } else if let b = try? c.decode(Bool.self, forKey: .answer) {
            answer = b ? "true" : "false"
        } else if let d = try? c.decode(Double.self, forKey: .answer) {
            answer = (d == d.rounded() && abs(d) < 1e15) ? String(Int(d)) : String(d)
        } else {
            throw DecodingError.dataCorruptedError(forKey: .answer, in: c, debugDescription: "answer is not a string, array, bool or number")
        }
    }
}

/// Outgoing { questionId, answer } for POST /home-punches/:id/notes.
struct HomeNoteAnswerPayload: Encodable {
    let questionId: Int
    let answer: String
}

/// One role segment of a punch (clock-in role, each switch, manager fixes).
struct HomePunchLeg: Decodable, Identifiable, Hashable {
    let id: Int
    let role: String
    let clientId: String?
    let clientName: String?
    let label: String?
    let startedLabel: String?
    let endedLabel: String?
}

struct HomePunch: Decodable, Identifiable, Hashable {
    let id: Int
    let homeId: String
    let homeName: String?
    let clockIn: String?
    let clockOut: String?
    let clockInLabel: String?
    let clockOutLabel: String?
    let role: String
    let roleLabel: String?
    let clientId: String?
    let clientName: String?
    let residents: [HomeResident]?
    let legs: [HomePunchLeg]?
    let roster: [HomeRosterEntry]?
    let staffing: HomeStaffing?
    let notes: [HomePunchNote]?
    // Closed punches only (myState.recent): late-note window state.
    let editable: Bool?
    let lockedReason: String?
    let lastDay: String?
}

struct HomesResponse: Decodable {
    let homes: [HomeInfo]
    let open: HomePunch?
    let recent: [HomePunch]?   // closed shifts, last 14 days (late notes)
    let shifts: [HomeScheduledShift]?  // v0.4.807: my scheduled home shifts, today → +7d (empty for non-CLA)
    let roles: [String]?     // legacy global list — prefer homes[].roles
}

struct HomeRosterResponse: Decodable {
    let homeId: String
    let homeName: String?
    let roster: [HomeRosterEntry]
    let staffing: HomeStaffing?
}

struct HomePunchEnvelope: Decodable { let punch: HomePunch }

struct HomePunchNotesResponse: Decodable {
    let punchId: Int
    let notes: [HomePunchNote]
    let editable: Bool?
    let lockedReason: String?
    let lastDay: String?
    /// Build 121 — the visit questions that apply to each resident's note on
    /// this shift, keyed by clientId (server v0.4.736+). Missing on older
    /// servers → empty; a bad question is dropped, not fatal.
    let questions: [String: [ServerDocQuestion]]

    enum CodingKeys: String, CodingKey { case punchId, notes, editable, lockedReason, lastDay, questions }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        punchId = try c.decode(Int.self, forKey: .punchId)
        notes = try c.decode([HomePunchNote].self, forKey: .notes)
        editable = try c.decodeIfPresent(Bool.self, forKey: .editable)
        lockedReason = try c.decodeIfPresent(String.self, forKey: .lockedReason)
        lastDay = try c.decodeIfPresent(String.self, forKey: .lastDay)
        let raw = (try? c.decodeIfPresent([String: [FailableDecodable<ServerDocQuestion>]].self, forKey: .questions)) ?? nil
        var out: [String: [ServerDocQuestion]] = [:]
        for (cid, list) in raw ?? [:] {
            out[cid] = list.compactMap { $0.value }.sorted { $0.sortOrder < $1.sortOrder }
        }
        questions = out
    }
}

struct HomePunchNoteSaveResponse: Decodable {
    let note: HomePunchNote
    let notes: [HomePunchNote]?
}

struct HomeClockInRequest: Encodable {
    let role: String?
    let clientId: String?
    let shiftId: Int?       // v0.4.807: clock in from a scheduled shift (role/clientId come from it)
    let lat: Double?
    let lng: Double?
    let accuracy: Double?
}

struct HomeRoleRequest: Encodable {
    let role: String
    let clientId: String?
    let swap: Bool?
}

struct HomeNoteRequest: Encodable {
    let clientId: String?
    let body: String
    /// nil = leave stored answers untouched (server only replaces answers when
    /// an array is sent); [] = clear them.
    let questionAnswers: [HomeNoteAnswerPayload]?
}

/// Server 4xx for home punches: { reason, error, mainStaffId?, mainStaffName? }.
struct HomePunchErrorResponse: Decodable {
    let reason: String?
    let error: String?
    let mainStaffName: String?
}

/// Typed conflict so the role sheet can offer the swap on the server's
/// main_taken code instead of sniffing the sentence.
enum HomePunchConflict: LocalizedError {
    case mainTaken(message: String, staffName: String?)
    var errorDescription: String? {
        switch self { case .mainTaken(let m, _): return m }
    }
}

/// ✨ AI Review wire shapes (server v0.4.458).
struct AIReviewTextResponse: Decodable {
    let rewritten: String
    let model: String?
    let unchanged: Bool?
}

struct AIReviewErrorResponse: Decodable {
    let error: String?
    let message: String?
}

// MARK: - Staff Documents (v0.4.194 — compliance vault, no offline support)

struct StaffDocumentSlot: Decodable, Identifiable {
    let typeId: Int
    let name: String
    let category: String
    let statusKey: String
    let statusLabel: String
    let chip: String
    let expiresOn: String?
    let rejectReason: String?
    let fileName: String?
    // v0.4.368 (HR review queue) — ALL optional so older servers keep decoding.
    /// The current document row id — target for dispute/confirm POSTs.
    let docId: Int?
    /// ISO expiration (YYYY-MM-DD) — feeds the Fix-date picker.
    let expiresOnIso: String?
    /// 'ai' | 'computed' | 'manual' | 'staff-confirmed'
    let dateSource: String?
    /// Why the doc sits in HR review ('disputed', 'date-extend', …) — only on needs_review.
    let reviewReason: String?
    /// Verbatim printed text the AI read the expiration from.
    let evidence: String?
    /// True on an AI rejection — shows "This is the right document".
    let canDispute: Bool?
    /// True on an AI-dated accept — shows the expiration confirm card.
    let needsConfirm: Bool?
    var id: Int { typeId }
}

struct StaffDocumentsResponse: Decodable {
    let documents: [StaffDocumentSlot]
}

struct StaffDocumentUploadResponse: Decodable {
    let ok: Bool
    let message: String?
}

// MARK: - Work tab (v0.4.273 — To-Dos + derived items, ONLINE-ONLY)

/// One row on the Work tab. `kind == "todo"` is a real, checkable to-do from
/// the `todos` table; `kind == "auto"` is a derived line that clears itself
/// when the underlying work is done (never checkable). Most auto items carry
/// a `webPath` into the web app; `native == "documents"` routes to the native
/// My Documents screen, and `native == "documentation"` (server v0.4.333)
/// routes to the native DocumentationView for `visitId` — falling back to
/// `webPath` when the visit isn't in the app's fetched set. Treat any UNKNOWN
/// `native` value as "use webPath": that fallback is what keeps older builds
/// from dead-ending when the server learns a new destination.
struct WorkItem: Decodable, Identifiable {
    let key: String
    let kind: String
    let category: String?
    let title: String
    let detail: String?
    let dueDate: String?
    let overdue: Bool
    var done: Bool
    let checkable: Bool
    let todoId: Int?
    let webPath: String?
    let native: String?
    /// Server visit id (e.g. "V-2027") for documentation items — used to
    /// resolve the native DocumentationView destination.
    let visitId: String?
    /// Scheduled shift id for `native == "missedshift"` items (server
    /// v0.4.505, build 71) — resolves the in-app missed-shift sheet.
    let shiftId: Int?
    /// Build 126 / server v0.4.833 (docs/MOBILE_TODO_GROUPS.md) — all optional,
    /// absent on older servers. `groupKey` is set on a member of a formed
    /// group (informational on flat items); `badge` is "draft saved" |
    /// "started" | null on documentation lines; `team` marks team lines.
    let groupKey: String?
    let badge: String?
    let team: Bool?
    /// Group rows only (`kind == "group"`, which appears ONLY inside
    /// `groupedItems`): the true total, the "open the full list" link shown as
    /// the last row of the expansion, and the member lines (ordinary items,
    /// never checkable).
    let count: Int?
    let footer: WorkGroupFooter?
    let children: [WorkItem]?
    var id: String { key }
    var isTodo: Bool { kind == "todo" }
    var isGroup: Bool { kind == "group" }
}

struct WorkGroupFooter: Decodable {
    let title: String
    let webPath: String?
}

struct WorkTeamRollup: Decodable {
    let total: Int
    let overdue: Int
    let webPath: String?
}

/// My Documents status roll-up for the Work tab's Documents row (server
/// v0.4.337). Derived SERVER-side from the same `docAlertsForStaff` builder
/// that produces the `staffdoc` items in `items`, so the badge can never
/// disagree with the list. Optional: older servers omit it and the row simply
/// renders plain, exactly as it did before.
struct WorkDocSummary: Decodable {
    let total: Int
    let rejected: Int
    let expired: Int
    let missing: Int
    let expiring: Int
    /// "danger" | "warn" | "ok" — decided server-side for every client.
    let chip: String
    let label: String
    /// Something the staff member must actually re-upload or replace.
    var needsAction: Bool { rejected + expired > 0 }
}

struct WorkTodosResponse: Decodable {
    let items: [WorkItem]
    let teamRollup: WorkTeamRollup?
    let docSummary: WorkDocSummary?
    let openCount: Int
    /// Build 126 / server v0.4.833 — the same rows as `items` with each formed
    /// group (2+ members) collapsed into one `kind == "group"` row, already
    /// sorted by the server. nil on older servers → render `items` exactly as
    /// before. Decoded with `try?`: a malformed grouped list can never cost
    /// the user the flat list.
    let groupedItems: [WorkItem]?
    /// Badge count for `groupedItems` (a group counts as ONE). `openCount`
    /// still counts the flat list.
    let groupedOpenCount: Int?

    private enum CodingKeys: String, CodingKey {
        case items, teamRollup, docSummary, openCount, groupedItems, groupedOpenCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decode([WorkItem].self, forKey: .items)
        teamRollup = try c.decodeIfPresent(WorkTeamRollup.self, forKey: .teamRollup)
        docSummary = try c.decodeIfPresent(WorkDocSummary.self, forKey: .docSummary)
        openCount = try c.decode(Int.self, forKey: .openCount)
        groupedItems = (try? c.decodeIfPresent([WorkItem].self, forKey: .groupedItems)) ?? nil
        groupedOpenCount = (try? c.decodeIfPresent(Int.self, forKey: .groupedOpenCount)) ?? nil
    }
}

// BEGIN work-groups-source
/// Build 126 — pure Work-tab list logic for the grouped To-Do payload (server
/// v0.4.833, docs/MOBILE_TODO_GROUPS.md). No SwiftUI: spliced out and executed
/// by docs/work-groups-check/check.sh.
enum WorkListRow: Identifiable {
    case item(WorkItem)
    case group(WorkItem, expanded: Bool)
    case child(WorkItem, groupKey: String)
    case footer(WorkGroupFooter, groupKey: String)

    var id: String {
        switch self {
        case .item(let i): return i.key
        case .group(let g, _): return g.key
        case .child(let i, let gk): return "\(gk)/\(i.key)"
        case .footer(_, let gk): return "\(gk)/footer"
        }
    }
}

enum WorkListModel {
    /// The rows the tab renders, in server order: `groupedItems` when the
    /// server sent it, otherwise the legacy flat `items`.
    static func topLevel(_ r: WorkTodosResponse) -> [WorkItem] {
        r.groupedItems ?? r.items
    }

    static func isGrouped(_ r: WorkTodosResponse) -> Bool {
        r.groupedItems != nil
    }

    /// Tab badge (excluding the team roll-up row the view adds on top):
    /// `groupedOpenCount` when grouped (a group counts as one), else the
    /// legacy `openCount` — byte-for-byte the old behaviour.
    static func badgeCount(_ r: WorkTodosResponse) -> Int {
        if let grouped = r.groupedItems {
            return r.groupedOpenCount ?? openCount(grouped)
        }
        return r.openCount
    }

    /// Open top-level rows (a group is one row). Used after a local toggle.
    static func openCount(_ rows: [WorkItem]) -> Int {
        rows.filter { !$0.done }.count
    }

    /// Every actionable line, with group members flattened in — what the
    /// view scans for native destinations it still needs to resolve.
    static func leaves(_ rows: [WorkItem]) -> [WorkItem] {
        rows.flatMap { $0.isGroup ? ($0.children ?? []) : [$0] }
    }

    /// Flatten top-level rows into list rows. A group is collapsed unless its
    /// key is in `expanded`; expanded, it is followed by its children, then
    /// its footer link (last row of the expansion).
    static func visibleRows(_ rows: [WorkItem], expanded: Set<String>) -> [WorkListRow] {
        var out: [WorkListRow] = []
        for row in rows {
            guard row.isGroup else { out.append(.item(row)); continue }
            let gk = row.groupKey ?? row.key
            let open = expanded.contains(gk)
            out.append(.group(row, expanded: open))
            guard open else { continue }
            for child in row.children ?? [] { out.append(.child(child, groupKey: gk)) }
            if let footer = row.footer { out.append(.footer(footer, groupKey: gk)) }
        }
        return out
    }
}
// END work-groups-source

struct ToggleTodoResponse: Decodable {
    let ok: Bool
    let done: Bool
}

// MARK: - eMAR (v0.4.274 — Today-tab medications, ONLINE-ONLY)

/// One due (scheduled) administration slot for today. `recordable` is decided
/// SERVER-side (pending/missed with nothing recorded yet). `dueTimeLabel` is a
/// wall-clock label rendered by the server — display it as given, never run
/// `dueTime` through a device-timezone conversion.
///
/// 🔑 build 33 / server v0.4.295 — the GIVE WINDOW fields.
/// 🔒 build 44 / server v0.4.322 — `recordable` is now NARROWED to the give
///    window on the server (Nick 2026-08-28: "for future medications and past
///    missed ones, you should not be able to document refused or held. It was
///    missed, that's it."). A missed or not-yet-open dose arrives with
///    `recordable: false`, so the Record button disappears; only the window
///    chip + status chip explain why. Missed is final — the repair path is a
///    manager correction on the web dashboard.
///
///   `recordable`  = "staff can write a first record on this slot RIGHT NOW"
///   `giveAllowed` = the flag a client hides/disables its GIVEN option on.
///
/// ⚠️ THESE ARE A HINT, NOT THE CONTROL. `emar-core.recordAdministration`
/// refuses a late `given` no matter which client sends it (clean 409 +
/// `window` state), which is what makes the rule binding on builds ≤32 that
/// know nothing about these fields. Never treat the client-side hide as the
/// enforcement — always surface the server's 409 reason if a race slips
/// through (a dose can go missed while the sheet is open).
///
/// All five are OPTIONAL on purpose: a server that predates v0.4.295, or the
/// `MockData` demo payload, simply omits them and the app falls back to the
/// pre-window behaviour instead of failing to decode the whole due list.
struct DueMedication: Decodable, Identifiable {
    let id: Int
    let clientId: String
    let clientName: String
    let medName: String
    let instructions: String?
    let route: String?
    let dueTime: String?
    let dueTimeLabel: String?
    let status: String
    let late: Bool
    let initials: String?
    let recordable: Bool
    let giveAllowed: Bool?
    /// 'none' (no due_at — unconstrained) | 'early' | 'open' | 'closed'
    let giveWindowState: String?
    let giveWindowOpensLabel: String?
    let giveWindowClosesLabel: String?
    let giveWindowReason: String?
    /// build 72 / server v0.4.533 — CORRECTIONS from the phone (Todoist
    /// 6hWcVX84mgjMCvMH). All optional: older servers omit them.
    ///   `canCorrect`   — the SERVER's decision that this token may correct
    ///                    this row right now (manager tier = no limit;
    ///                    DSP / Lifesharing Provider = inside the role's hours
    ///                    limit, 48h by default). The app never guesses from a
    ///                    role — the button is drawn iff this is true.
    ///   `isCorrection` — a correction marker for the row. The correction
    ///                    REASON is never in the payload at all (Nick: "internal
    ///                    processes only").
    ///   `date` / `dateLabel` — the dose's date (earlier-dose rows).
    let canCorrect: Bool?
    let isCorrection: Bool?
    let date: String?
    let dateLabel: String?
    /// build 85 / server v0.4.613 — the ADMINISTERED time of a given row.
    /// Nick (2026-09-22) corrected a 10:35 dose to "administered 10:30", got
    /// the success alert, and the row kept reading 10:35: the server had
    /// stored 10:30 all along but this payload only ever carried the
    /// scheduled slot, so the app had nothing to show. `givenAtLabel` is a
    /// server-rendered wall-clock label in the AGENCY clock (same rule as
    /// `dueTimeLabel` — display as given, never convert on the device);
    /// `givenAt` is the ISO instant. Both nil unless status is given, and
    /// both optional so an older server / MockData still decodes.
    let givenAt: String?
    let givenAtLabel: String?

    /// Missing field (old server / mock data) ⇒ fall back to `recordable`, the
    /// pre-v0.4.295 behaviour. Never default to `false`: that would hide Given
    /// on every dose the moment the app talked to an older backend.
    var canGive: Bool { giveAllowed ?? recordable }

    /// The Correct button: server-decided, and only on a row that is NOT
    /// first-recordable (recorded, or auto-missed). Never inferred client-side.
    var offersCorrection: Bool { (canCorrect ?? false) && !recordable }

    /// The administered-time chip text for a GIVEN row: the server's label
    /// when it differs from the scheduled slot ("given 10:30 AM" on a 10:35
    /// dose), nil otherwise — a dose given exactly on its slot needs no second
    /// clock. A row that is not `given`, or an old server, shows nothing.
    var administeredChip: String? {
        guard status == "given", let g = givenAtLabel, !g.isEmpty else { return nil }
        if let d = dueTimeLabel, d == g { return nil }
        return "given \(g)"
    }

    /// The current record's administered instant (server ISO-8601, offset or
    /// Z, with or without fractional seconds), for the correction sheet's
    /// picker default. nil when the row is not given / old server.
    var givenAtInstant: Date? {
        guard status == "given", let s = givenAt, !s.isEmpty else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    /// Default for the correction sheet's "time administered" picker: the
    /// dose's scheduled time on its date, in the AGENCY timezone. Falls back to
    /// now when the server sent no date/time.
    var scheduledInstant: Date? {
        guard let d = date, let t = dueTime else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: "\(d) \(t)")
    }

    /// True when the server told us the window is shut (either side of it).
    /// 'none' is NOT a closed window — it means the dose has no due time at
    /// all and is unconstrained.
    /// ⚠️ build 44 — keyed on "unrecorded" (status), NOT on `recordable`:
    /// since server v0.4.322 an out-of-window dose is no longer recordable at
    /// all, and the chip must still render on exactly those rows so staff see
    /// WHY there is no button.
    var windowBlocked: Bool {
        guard status == "pending" || status == "missed", initials == nil,
              let s = giveWindowState else { return false }
        return (s == "early" || s == "closed") && !canGive
    }

    /// Short chip text mirroring the web's my-day.ejs treatment:
    /// early → "opens 7:00 PM", closed → "window closed".
    var windowChipLabel: String? {
        guard windowBlocked else { return nil }
        if giveWindowState == "early" {
            if let opens = giveWindowOpensLabel { return "opens \(opens)" }
            return "not open yet"
        }
        if let closes = giveWindowClosesLabel { return "window closed \(closes)" }
        return "window closed"
    }

    /// The server's own prose refusal, shown in the record sheet so staff read
    /// the same sentence the API would have returned on a 409.
    var windowExplanation: String? {
        guard windowBlocked else { return nil }
        if let reason = giveWindowReason, !reason.isEmpty { return reason }
        if giveWindowState == "early", let opens = giveWindowOpensLabel {
            return "Too early — this dose cannot be recorded as given until \(opens)."
        }
        if let closes = giveWindowClosesLabel {
            return "This dose is past its one-hour window (it closed at \(closes)) and can no longer be recorded as given."
        }
        return "This dose is outside its one-hour give window."
    }
}

/// A PRN (as-needed) medication available to record for an individual on
/// today's shifts. Recording requires a reason; result is optional.
struct PrnMedication: Decodable, Identifiable {
    let id: Int
    let clientId: String
    let clientName: String
    let name: String
    let prnReason: String?
    let instructions: String?
    let route: String?
}

struct MedicationsResponse: Decodable {
    let due: [DueMedication]
    let prnMeds: [PrnMedication]
    let enabledClientIds: [String]
    /// build 72 / server v0.4.533 — earlier doses (yesterday + the day
    /// before) open to correction, and the role's hours limit (nil = none).
    /// Optional: absent on older servers.
    let correctable: [DueMedication]?
    let correctionWindowHours: Int?
    let canCorrectAny: Bool?
    /// build 74 / server v0.4.552 — "Can record eMAR for others"
    /// (canRecordMedsForOthers): when true the correction sheet offers a
    /// staff picker populated from `onBehalfStaff` (ACTIVE staff inside the
    /// token's department scope). Optional: absent on older servers.
    let canRecordForOthers: Bool?
    let onBehalfStaff: [OnBehalfStaff]?
}

/// build 74 — a staff member a manager may attribute a correction to.
struct OnBehalfStaff: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
}

/// build 72 — the body for POST /api/emar/administrations/:id/correct.
/// `given_at` is ISO-8601 WITH offset (the server also accepts an agency
/// wall-clock string; the app always sends the unambiguous form).
struct CorrectAdministrationBody: Encodable {
    let action: String
    let notes: String
    let given_at: String?
    /// build 74 — blank/nil = myself; a staff id = record on their behalf
    /// (server requires canRecordMedsForOthers, else 403).
    let on_behalf_staff_id: String?
}

struct CorrectAdministrationResponse: Decodable {
    let ok: Bool
    let newId: Int?
    let givenAt: String?
}

struct RecordAdministrationResponse: Decodable {
    let ok: Bool
    let late: Bool?
}

// MARK: - API Errors

enum APIError: LocalizedError {
    case unauthorized(String)
    case conflict(String)
    case forbidden(String)
    case networkError(Error)
    case serverError(Int, String)
    case decodingError(Error)
    /// The server returned 2xx — the write SUCCEEDED — but the response body
    /// couldn't be decoded. This must never be treated as "the write failed":
    /// the V-2032 incident (2026-08-28) was a saved punch the app deleted
    /// because the 201 body was unreadable.
    case responseUnreadable(Error)
    /// Build 83 — a clock-in the server refused (409 `visit_in_progress`)
    /// because the caller is STILL CLOCKED IN on another visit. Carries the
    /// server's human message and, on server v0.4.604+, the blocking visit
    /// so the UI can name it and take the user to it. Nothing was saved.
    case stillClockedIn(String, BlockingVisit?)

    var errorDescription: String? {
        switch self {
        case .unauthorized(let msg): return msg
        case .conflict(let msg): return msg
        case .forbidden(let msg): return msg
        case .stillClockedIn(let msg, _): return msg
        case .networkError(let err):
            if isCancellation { return "Request was interrupted" }
            return "Connection error: \(err.localizedDescription)"
        case .serverError(let code, let msg): return "Server error (\(code)): \(msg)"
        case .decodingError(let err): return "Data error: \(err.localizedDescription)"
        case .responseUnreadable:
            return "Your punch was recorded but the app couldn't read the response \u{2014} it will re-sync automatically."
        }
    }

    /// Build 83 — classify a 409 from a clock-in route: the "still clocked
    /// in" refusal becomes `.stillClockedIn` (with the named blocker when the
    /// server sent one); any other 409 stays `.conflict` with the server text.
    static func clockInConflict(_ data: Data, fallback: String) -> APIError {
        let body = try? JSONDecoder().decode(ClockInRefusalBody.self, from: data)
        let msg = body?.error ?? fallback
        if let b = body, b.isVisitInProgress {
            return .stillClockedIn(msg, b.blockingVisit ?? b.blockingVisits?.first)
        }
        return .conflict(msg)
    }

    var isNetworkError: Bool {
        if case .networkError = self { return true }
        return false
    }

    /// True when the local record must be RETAINED and queued for re-sync:
    /// either the request may never have reached the server (network error) or
    /// it provably DID and succeeded (2xx with an unreadable body). A punch the
    /// user physically made must never vanish from the UI on these — the
    /// server-side idempotency check makes the replay safe.
    var isRetainable: Bool {
        if case .networkError = self { return true }
        if case .responseUnreadable = self { return true }
        return false
    }

    /// True ONLY when the device itself has no usable network path. This is
    /// the one condition that may be reported to a caregiver as "no internet".
    /// A REQUEST TIMEOUT IS NOT OFFLINE: before build 111 AI Assist showed
    /// "No internet connection" whenever /ai-draft outran the client's 25 s
    /// ceiling, on a phone that was demonstrably online (Nick, 2026-10-05).
    var isOffline: Bool {
        guard case .networkError(let err) = self else { return false }
        guard let urlError = err as? URLError else { return false }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost,
             .dataNotAllowed, .internationalRoamingOff:
            return true
        default:
            return false
        }
    }

    /// True when the request outran its own timeoutInterval. The work may well
    /// have SUCCEEDED server-side — never phrase this as "failed" or "offline".
    var isTimeout: Bool {
        guard case .networkError(let err) = self else { return false }
        return (err as? URLError)?.code == .timedOut
    }

    /// True when the underlying error is a task/request cancellation
    /// (NSURLErrorCancelled or Swift CancellationError).  These should
    /// never be surfaced to the user as real failures.
    var isCancellation: Bool {
        guard case .networkError(let err) = self else { return false }
        if let urlError = err as? URLError, urlError.code == .cancelled { return true }
        if err is CancellationError { return true }
        return false
    }
}

// MARK: - Offline Queue Item

struct QueuedAction: Identifiable, Codable {
    let id: UUID
    let type: ActionType
    let shiftId: Int?
    let visitId: String?
    let lat: Double?
    let lng: Double?
    let accuracy: Double?
    /// Manually entered service address (GPS-unavailable fallback punch).
    let address: String?
    let createdAt: Date
    // Note fields (for offline note queuing)
    let noteText: String?
    // Non-billable fields (for offline queuing)
    let nbCategory: String?
    let nbMinutes: Int?
    let nbNote: String?
    let nbDate: String?
    // Unscheduled visit fields (F1 offline)
    let unschedClientIds: [String]?
    let unschedService: String?
    let unschedClientName: String?   // F2 unlisted individual name
    let localVisitId: UUID?          // Links to the optimistic local Visit
    // Clock-out fields
    let signature: String?           // Base64 PNG for offline clock-out
    let signatureSkipReason: String? // Signature skip reason for offline clock-out
    // Time fix fields (offline time-fix queuing)
    let timeFixNewIn: String?
    let timeFixNewOut: String?
    let timeFixReason: String?
    // Manual time entry fields (non-EVV services, offline queuing)
    let manualStart: String?
    let manualEnd: String?
    /// Build 62 — "YYYY-MM-DD" the entry was dated when it was QUEUED. Without
    /// it a back-dated entry made offline would replay as TODAY whenever the
    /// phone reconnected, silently moving a visit to the wrong day. Optional so
    /// queues persisted by older builds still decode.
    let manualDate: String?
    /// Build 80 — the delivery mode chosen when the entry was QUEUED
    /// ("consult" / "in_person" / nil). A consult recorded offline must replay
    /// as a consult, or the server would refuse the typed times on a punch
    /// service. Optional so older persisted queues decode.
    let deliveryMode: String?
    // Retry tracking
    var retryCount: Int

    /// EVV punches are the legal record — these action types are NEVER
    /// silently discarded from the offline queue, no matter how many times
    /// the server rejects them.
    var isPunch: Bool {
        switch type {
        case .clockIn, .clockOut, .unscheduledVisit, .manualTime: return true
        case .addNote, .nonBillable, .timeFix: return false
        }
    }

    enum ActionType: String, Codable {
        case clockIn
        case clockOut
        case addNote
        case nonBillable
        case unscheduledVisit
        case timeFix
        case manualTime
    }

    enum CodingKeys: String, CodingKey {
        case id, type, shiftId, visitId, lat, lng, accuracy, address, createdAt
        case noteText, nbCategory, nbMinutes, nbNote, nbDate
        case unschedClientIds, unschedService, unschedClientName, localVisitId
        case signature, signatureSkipReason, timeFixNewIn, timeFixNewOut, timeFixReason, retryCount
        case manualStart, manualEnd, manualDate, deliveryMode
    }

    init(id: UUID, type: ActionType, shiftId: Int?, visitId: String?,
         lat: Double?, lng: Double?, accuracy: Double?, address: String? = nil, createdAt: Date,
         noteText: String? = nil, nbCategory: String? = nil, nbMinutes: Int? = nil,
         nbNote: String? = nil, nbDate: String? = nil,
         unschedClientIds: [String]? = nil, unschedService: String? = nil,
         unschedClientName: String? = nil, localVisitId: UUID? = nil,
         signature: String? = nil,
         signatureSkipReason: String? = nil,
         timeFixNewIn: String? = nil, timeFixNewOut: String? = nil, timeFixReason: String? = nil,
         manualStart: String? = nil, manualEnd: String? = nil, manualDate: String? = nil,
         deliveryMode: String? = nil,
         retryCount: Int = 0) {
        self.id = id
        self.type = type
        self.shiftId = shiftId
        self.visitId = visitId
        self.lat = lat
        self.lng = lng
        self.accuracy = accuracy
        self.address = address
        self.createdAt = createdAt
        self.noteText = noteText
        self.nbCategory = nbCategory
        self.nbMinutes = nbMinutes
        self.nbNote = nbNote
        self.nbDate = nbDate
        self.unschedClientIds = unschedClientIds
        self.unschedService = unschedService
        self.unschedClientName = unschedClientName
        self.localVisitId = localVisitId
        self.signature = signature
        self.signatureSkipReason = signatureSkipReason
        self.timeFixNewIn = timeFixNewIn
        self.timeFixNewOut = timeFixNewOut
        self.timeFixReason = timeFixReason
        self.manualStart = manualStart
        self.manualEnd = manualEnd
        self.manualDate = manualDate
        self.deliveryMode = deliveryMode
        self.retryCount = retryCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        type = try c.decode(ActionType.self, forKey: .type)
        shiftId = try c.decodeIfPresent(Int.self, forKey: .shiftId)
        visitId = try c.decodeIfPresent(String.self, forKey: .visitId)
        lat = try c.decodeIfPresent(Double.self, forKey: .lat)
        lng = try c.decodeIfPresent(Double.self, forKey: .lng)
        accuracy = try c.decodeIfPresent(Double.self, forKey: .accuracy)
        address = try c.decodeIfPresent(String.self, forKey: .address)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        noteText = try c.decodeIfPresent(String.self, forKey: .noteText)
        nbCategory = try c.decodeIfPresent(String.self, forKey: .nbCategory)
        nbMinutes = try c.decodeIfPresent(Int.self, forKey: .nbMinutes)
        nbNote = try c.decodeIfPresent(String.self, forKey: .nbNote)
        nbDate = try c.decodeIfPresent(String.self, forKey: .nbDate)
        unschedClientIds = try c.decodeIfPresent([String].self, forKey: .unschedClientIds)
        unschedService = try c.decodeIfPresent(String.self, forKey: .unschedService)
        unschedClientName = try c.decodeIfPresent(String.self, forKey: .unschedClientName)
        localVisitId = try c.decodeIfPresent(UUID.self, forKey: .localVisitId)
        signature = try c.decodeIfPresent(String.self, forKey: .signature)
        signatureSkipReason = try c.decodeIfPresent(String.self, forKey: .signatureSkipReason)
        timeFixNewIn = try c.decodeIfPresent(String.self, forKey: .timeFixNewIn)
        timeFixNewOut = try c.decodeIfPresent(String.self, forKey: .timeFixNewOut)
        timeFixReason = try c.decodeIfPresent(String.self, forKey: .timeFixReason)
        manualStart = try c.decodeIfPresent(String.self, forKey: .manualStart)
        manualEnd = try c.decodeIfPresent(String.self, forKey: .manualEnd)
        manualDate = try c.decodeIfPresent(String.self, forKey: .manualDate)
        deliveryMode = try c.decodeIfPresent(String.self, forKey: .deliveryMode)
        retryCount = (try? c.decodeIfPresent(Int.self, forKey: .retryCount)) ?? 0
    }
}

// MARK: - Session-expiry notification (build 46)

extension Notification.Name {
    /// Posted by APIClient when an authenticated call got a 401 that SURVIVED
    /// a token-refresh attempt — the session is genuinely over. AppState
    /// observes this centrally and performs the clean sign-out (queued
    /// punches preserved on disk, build 45) + returns to the login screen
    /// with a plain explanation. Handled here — in the shared networking
    /// layer — so every call inherits it, including screens that render
    /// their errors inline and never touch surfaceServerError.
    static let evvSessionExpired = Notification.Name("EVVSessionExpired")
}

// MARK: - API Client

actor APIClient {
    static let shared = APIClient()

    let baseURL: String

    private var token: String?

    /// True while a 401-triggered token refresh is in flight — parallel 401s
    /// wait for it instead of stampeding the refresh endpoint.
    private var refreshingAfter401 = false

    /// Default base URL: the `EVV_BASE_URL` launch-environment override (UI-test
    /// harnesses) wins; otherwise the BUNDLE decides (Info.plist `EVVAPIBaseURL`,
    /// fed by the per-target xcconfig — live and staging are the same code built
    /// twice; see `AppEnvironment`).
    init(baseURL: String = ProcessInfo.processInfo.environment["EVV_BASE_URL"] ?? AppEnvironment.apiBaseURL) {
        self.baseURL = baseURL
    }

    func setToken(_ token: String?) {
        self.token = token
    }

    func getToken() -> String? {
        return token
    }

    // MARK: - Login

    func login(email: String, password: String) async throws -> LoginResponse {
        let url = URL(string: "\(baseURL)/login")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(LoginRequest(email: email, password: password))
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if statusCode == 401 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Invalid credentials"
            throw APIError.unauthorized(errBody)
        }
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Login failed"
            throw APIError.serverError(statusCode, errBody)
        }

        do {
            let loginResponse = try JSONDecoder().decode(LoginResponse.self, from: data)
            self.token = loginResponse.token
            return loginResponse
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Google Login

    func loginWithGoogle(idToken: String) async throws -> LoginResponse {
        let url = URL(string: "\(baseURL)/login/google")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(GoogleLoginRequest(idToken: idToken))
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if statusCode == 401 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Invalid credentials"
            throw APIError.unauthorized(errBody)
        }
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not authorized"
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Google login failed"
            throw APIError.serverError(statusCode, errBody)
        }

        do {
            let loginResponse = try JSONDecoder().decode(LoginResponse.self, from: data)
            self.token = loginResponse.token
            return loginResponse
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Token refresh

    /// Sliding session renewal (server v0.4.275). Tokens expire after 12h
    /// (HIPAA automatic logoff); refreshing while the app is in active use
    /// keeps a long shift alive without weakening the expiry.
    /// Also the recovery path for a 401 (build 46) — see refreshAfter401.
    /// Returns true only for a 200 with a decodable body — i.e. the server
    /// accepted the session and delivered a current X-EVV-App-Update header:
    /// performRequest -> transportRequest -> sendStamped, and sendStamped
    /// hands EVERY response to AppUpdateGate.observe(_:) — so a refresh that
    /// returns true has already updated gate.rules (pinned in
    /// docs/signout-queue-check/check.sh section 5). Offline, timed out, 401, 5xx all return
    /// false; the forced-update block screen (build 102) uses this to say
    /// honestly that it could NOT get current rules. A failed refresh is
    /// still best-effort: the current token is left in place either way.
    @discardableResult
    func refreshToken() async -> Bool {
        guard token != nil else { return false }
        let url = URL(string: "\(baseURL)/token/refresh")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        addAuth(&request)
        request.timeoutInterval = 15
        guard let (data, response) = try? await performRequest(request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let refreshed = try? JSONDecoder().decode(TokenRefreshResponse.self, from: data)
        else { return false }
        self.token = refreshed.token
        return true
    }

    // MARK: - Web session handoff (build 97 / server v0.4.641)

    /// One-time signed-in URL for a web-portal path. The server mints a 60s
    /// single-use token bound to THIS session's staff account; loading the
    /// returned URL sets the normal web session cookie and redirects to
    /// `path` — so in-app web views (Work tab, ISP sign-off) open already
    /// signed in instead of greeting an authenticated user with the Google
    /// sign-in page (Nick 2026-09-23: "is there a way to just have me signed
    /// in already since I'm already authed from the app?").
    private struct WebHandoffRequest: Encodable { let next: String }
    private struct WebHandoffResponse: Decodable { let path: String }

    /// The portal shares the API host; strip the /api suffix. (The one copy —
    /// WorkView.openWeb and PendingAcknowledgementsCard used to each derive it.)
    nonisolated var portalBaseURL: String {
        baseURL.hasSuffix("/api") ? String(baseURL.dropLast(4)) : baseURL
    }

    // Internal (not private) since 2027-01-01: Unity AI (UnityWebSession) reuses this
    // exact exchange to mint the dashboard session its /ai calls ride on.
    func webHandoffPath(next: String) async throws -> String {
        let url = URL(string: "\(baseURL)/web-session/handoff")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(WebHandoffRequest(next: next))
        request.timeoutInterval = 10

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Handoff failed"
            throw APIError.serverError(statusCode, errBody)
        }
        return try JSONDecoder().decode(WebHandoffResponse.self, from: data).path
    }

    /// Signed-in URL for `path`, falling back to the plain portal URL when the
    /// exchange fails for any reason (offline, old server, 429…) — the web
    /// login gate then takes over, which is exactly the pre-build-97 behavior.
    /// Never throws: opening the page must not get flakier than it was.
    func portalURL(for path: String) async -> URL? {
        guard let direct = URL(string: portalBaseURL + path) else { return nil }
        if let handoffPath = try? await webHandoffPath(next: path),
           let handoff = URL(string: portalBaseURL + handoffPath) {
            return handoff
        }
        return direct
    }

    // MARK: - Shifts

    func fetchShifts() async throws -> [ServerShift] {
        let url = URL(string: "\(baseURL)/me/shifts")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch shifts"
            throw APIError.serverError(statusCode, errBody)
        }

        do {
            return try JSONDecoder().decode(ShiftsResponse.self, from: data).shifts
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Clock In

    func clockIn(shiftId: Int, lat: Double? = nil, lng: Double? = nil, accuracy: Double? = nil, address: String? = nil, secondStaffId: String? = nil) async throws -> ServerVisitInfo {
        let url = URL(string: "\(baseURL)/shifts/\(shiftId)/clock-in")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(ClockInRequest(lat: lat, lng: lng, accuracy: accuracy, address: address, secondStaffId: secondStaffId))
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if statusCode == 409 {
            // Build 83 — "still clocked in" is its own case, carrying the
            // blocking visit the server names (v0.4.604).
            throw APIError.clockInConflict(data, fallback: "Already clocked in")
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Clock in failed"
            throw APIError.serverError(statusCode, errBody)
        }

        do {
            return try JSONDecoder().decode(ClockInResponse.self, from: data).visit
        } catch {
            // 2xx reached: the punch is COMMITTED server-side. Never report
            // this as a failed write — see APIError.responseUnreadable.
            throw APIError.responseUnreadable(error)
        }
    }

    // MARK: - Manual Time Entry (non-EVV services)

    func manualTimeEntry(shiftId: Int, start: String, end: String) async throws -> ManualTimeResponse {
        let url = URL(string: "\(baseURL)/shifts/\(shiftId)/manual-time")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(ManualTimeRequest(start: start, end: end))
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if statusCode == 409 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Manual time entry not allowed"
            throw APIError.conflict(errBody)
        }
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not authorized"
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Manual time entry failed"
            throw APIError.serverError(statusCode, errBody)
        }

        do {
            return try JSONDecoder().decode(ManualTimeResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Clock Out

    func clockOut(visitId: String, lat: Double? = nil, lng: Double? = nil, accuracy: Double? = nil, signature: String? = nil, signatureSkipReason: String? = nil, address: String? = nil) async throws -> ServerVisitInfo {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/clock-out")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(ClockOutRequest(lat: lat, lng: lng, accuracy: accuracy, signature: signature, signatureSkipReason: signatureSkipReason, address: address))
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if statusCode == 409 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Already clocked out"
            throw APIError.conflict(errBody)
        }
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not authorized"
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Clock out failed"
            throw APIError.serverError(statusCode, errBody)
        }

        do {
            return try JSONDecoder().decode(ClockOutResponse.self, from: data).visit
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Claim Shift

    /// Result of POST /api/shifts/:id/claim. Server v0.4.621 records a
    /// REQUEST (`pending: true`) that a manager approves; older servers assign
    /// on the spot and return only `shift`.
    struct ClaimShiftResult {
        let shift: ServerShift
        let pending: Bool
        let message: String?
    }

    func claimShift(shiftId: Int) async throws -> ClaimShiftResult {
        let url = URL(string: "\(baseURL)/shifts/\(shiftId)/claim")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if statusCode == 409 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Shift no longer available"
            throw APIError.conflict(errBody)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to claim shift"
            throw APIError.serverError(statusCode, errBody)
        }

        // Decode defensively: try {"shift": ...} wrapper first, then bare shift
        struct WrappedClaimResponse: Decodable {
            let shift: ServerShift
            let pending: Bool?
            let message: String?
        }
        if let wrapped = try? JSONDecoder().decode(WrappedClaimResponse.self, from: data) {
            return ClaimShiftResult(shift: wrapped.shift, pending: wrapped.pending ?? false, message: wrapped.message)
        }
        do {
            return ClaimShiftResult(shift: try JSONDecoder().decode(ServerShift.self, from: data), pending: false, message: nil)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    /// Permanently claim one weekday of an open recurring rule (server
    /// v0.4.276). ONLINE-ONLY by design — never enqueued in the offline queue:
    /// a permanent claim of every future Monday must not fire silently hours
    /// after the staff member tapped it.
    func claimRuleWeekday(ruleId: Int, weekday: Int) async throws -> ClaimRuleResponse {
        let url = URL(string: "\(baseURL)/recurring/\(ruleId)/claim-weekday")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["weekday": weekday])
        request.timeoutInterval = 20

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        if statusCode == 409 {
            // Taken by someone else, or overlapping shifts — the server names
            // the clashing dates in the message.
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "That schedule is no longer available"
            throw APIError.conflict(errBody)
        }
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to pick up the weekday"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(ClaimRuleResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - History Visits

    func fetchHistoryVisits(days: Int = 14) async throws -> [ServerHistoryVisit] {
        let url = URL(string: "\(baseURL)/me/visits?days=\(days)")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch history"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(HistoryVisitsResponse.self, from: data).visits
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Requests (exceptions)

    func fetchRequests() async throws -> [ServerException] {
        let url = URL(string: "\(baseURL)/me/requests")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch requests"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(RequestsResponse.self, from: data).items
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Add Note

    func addNote(visitId: String, text: String) async throws -> NoteResponse {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/note")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(["text": text])
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not authorized"
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to add note"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(NoteResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Structured Documentation

    func fetchDocumentation(visitId: String) async throws -> DocumentationTemplateResponse {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/documentation")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch documentation"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(DocumentationTemplateResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    func submitDocumentation(visitId: String, outcomes: [[String: Any]], additionalComments: String, questionAnswers: [[String: Any]] = [], transportReviewedGoals: Bool? = nil, serviceLocation: String? = nil, aiAssisted: Bool = false, aiInputText: String? = nil, aiModel: String? = nil, attested: Bool = false, attestationTextVersion: String? = nil) async throws -> DocumentationSubmitResponse {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/documentation")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        var body: [String: Any] = [
            "outcomes": outcomes,
            "additionalComments": additionalComments,
            "questionAnswers": questionAnswers
        ]
        // Legacy compat: when the seeded transport question was answered Yes/No,
        // also send the old bool (server maps both ways; belt-and-suspenders).
        if let transport = transportReviewedGoals {
            body["transportReviewedGoals"] = transport
        }
        // Service Location (build 28): the server treats a PRESENT key as "this
        // client knows about the field" and validates it, so the key is only
        // sent when there is a real non-empty value to send.
        if let loc = serviceLocation, !loc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            body["serviceLocation"] = loc
        }
        if aiAssisted {
            body["aiAssisted"] = true
            if let inputText = aiInputText { body["aiInputText"] = inputText }
            if let model = aiModel { body["aiModel"] = model }
        }
        // 🖊 Staff sign-off (server v0.4.537). The key is sent ONLY when the
        // staff member actually ticked it — never defaulted to true, because
        // that would forge a signature. `textVersion` ECHOES the wording this
        // screen displayed so the stored signature provably covers the text
        // the signer read; the server rejects a version it does not know
        // rather than substituting its own.
        if attested {
            var attestation: [String: Any] = ["agreed": true]
            if let v = attestationTextVersion, !v.isEmpty { attestation["textVersion"] = v }
            body["staffAttestation"] = attestation
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not authorized"
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to submit documentation"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(DocumentationSubmitResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - AI Assist Draft

    func generateAIDraft(visitId: String, inputText: String) async throws -> AIDraftResponse {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/ai-draft")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        let body: [String: Any] = ["inputText": inputText]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        // Build 111 — a real Anthropic draft routinely runs 20-45 s (big system
        // prompt, 2048 max_tokens, non-streamed). The old 25 s ceiling made the
        // CLIENT give up first and throw URLError.timedOut, which AIAssistSheet
        // then showed as "No internet connection" on a phone that was provably
        // online (Nick, 2026-10-05 20:07 ET — the diagnostic log has successful
        // /api/me/individuals calls seconds either side of the failure).
        // CloudFront caps the origin response at 60 s, so 75 s guarantees the
        // SERVER's honest answer (200, or a 504/502) always arrives before the
        // client's own clock runs out. Never lower this below ~65 s.
        request.timeoutInterval = 75

        let startedAt = Date()
        DiagnosticLogger.shared.logAPI("AI draft requested for visit \(visitId) (\(inputText.count) chars, 75s ceiling)")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await performRequest(request)
        } catch {
            let secs = String(format: "%.1f", Date().timeIntervalSince(startedAt))
            let code = ((error as? APIError).flatMap { err -> Int? in
                if case .networkError(let underlying) = err { return (underlying as? URLError)?.code.rawValue }
                return nil
            }) ?? 0
            DiagnosticLogger.shared.logAPI("AI draft transport failure after \(secs)s (\(code)): \(error.localizedDescription)")
            throw error
        }
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let elapsed = String(format: "%.1f", Date().timeIntervalSince(startedAt))

        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "AI draft failed"
            DiagnosticLogger.shared.logAPI("AI draft failed: HTTP \(statusCode) after \(elapsed)s (\(errBody))")
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            let decoded = try JSONDecoder().decode(AIDraftResponse.self, from: data)
            DiagnosticLogger.shared.logAPI("AI draft returned in \(elapsed)s (model \(decoded.model ?? "unknown"))")
            return decoded
        } catch {
            DiagnosticLogger.shared.logAPI("AI draft body unreadable after \(elapsed)s: \(error.localizedDescription)")
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Voice Documentation Conversation

    // MARK: - ✨ AI Review (per-field rewrite, server v0.4.458)

    /// POST /api/visits/:id/ai-review-text — rewrite ONE note field's text
    /// toward the agency's Note Review criteria. Never writes to the visit; the
    /// caller replaces the field locally and offers Undo. Errors carry the
    /// server's human `message` when present (429 rate_limited, 503 unavailable,
    /// 502 ai_error, 400 too_long) so the row can show it inline.
    func aiReviewText(visitId: String, text: String, fieldKind: String, outcomeId: Int? = nil, questionId: Int? = nil) async throws -> AIReviewTextResponse {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/ai-review-text")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        var body: [String: Any] = ["text": text, "fieldKind": fieldKind]
        if let o = outcomeId { body["outcomeId"] = o }
        if let q = questionId { body["questionId"] = q }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 25

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let err = try? JSONDecoder().decode(AIReviewErrorResponse.self, from: data)
            throw APIError.serverError(statusCode, err?.message ?? err?.error ?? "AI Review failed")
        }
        do {
            return try JSONDecoder().decode(AIReviewTextResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    func docConversation(
        visitId: String,
        outcomes: [ConversationOutcome],
        individualName: String,
        service: String,
        history: [[String: String]],
        finish: Bool
    ) async throws -> DocConversationResponse {
        let url = URL(string: "\(baseURL)/ai/doc-conversation")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.timeoutInterval = 30 // Conversation turns may take a moment

        let outcomeDicts: [[String: Any]] = outcomes.map { o in
            var d: [String: Any] = ["title": o.title]
            if let g = o.goal { d["goal"] = g }
            return d
        }

        let body: [String: Any] = [
            "visitId": visitId,
            "outcomes": outcomeDicts,
            "individualName": individualName,
            "service": service,
            "history": history,
            "finish": finish,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0

        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Conversation request failed"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(DocConversationResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Non-Billable

    func createNonBillable(date: String?, category: String, minutes: Int, note: String) async throws -> NonBillableCreateResponse {
        let url = URL(string: "\(baseURL)/nonbillable")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        var body: [String: Any] = ["category": category, "minutes": minutes, "note": note]
        if let d = date { body["date"] = d }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to create non-billable entry"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(NonBillableCreateResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    func fetchNonBillable() async throws -> [NonBillableEntry] {
        let url = URL(string: "\(baseURL)/me/nonbillable")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch non-billable entries"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(NonBillableListResponse.self, from: data).entries ?? []
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Time Fix Request

    func requestTimeFix(visitId: String, newIn: String?, newOut: String?, reason: String) async throws -> ExceptionResponse {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/time-fix")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        var body: [String: Any] = ["reason": reason]
        if let ni = newIn { body["newIn"] = ni }
        if let no = newOut { body["newOut"] = no }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 409 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "A request is already pending for this visit."
            throw APIError.conflict(errBody)
        }
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not authorized"
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to submit time fix"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(ExceptionResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Assisted clock-out (server v0.4.662, Todoist 6hg2MJ8rwRrQ5RPH)

    /// GET /me/open-visits — READ-ONLY. The caller's own open visits plus the
    /// server-proposed clock-out for the oldest one (same shape as the 409
    /// visit_in_progress body). Writes nothing.
    func fetchOpenVisitsAssist() async throws -> OpenVisitsAssistResponse {
        let url = URL(string: "\(baseURL)/me/open-visits")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to load open visits"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(OpenVisitsAssistResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    /// POST /visits/:id/assisted-clock-out — files the confirmed clock-out as a
    /// time-fix CORRECTION (a manager approves it) and pauses the forgotten
    /// visit so the next clock-in is no longer refused. Never a direct punch.
    func assistedClockOut(visitId: String, newOut: String, reason: String) async throws -> AssistedClockOutResponse {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/assisted-clock-out")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["newOut": newOut, "reason": reason])
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 409 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "This visit can't be clocked out right now."
            throw APIError.conflict(errBody)
        }
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not authorized"
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to send the clock-out"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(AssistedClockOutResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Delete Request

    func requestDelete(visitId: String, reason: String) async throws -> DeleteVisitResponse {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/delete-request")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        let body: [String: Any] = ["reason": reason]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 409 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "A request is already pending for this visit."
            throw APIError.conflict(errBody)
        }
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not authorized"
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to submit delete request"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(DeleteVisitResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Individuals (for unscheduled visit)

    func fetchIndividuals() async throws -> [ServerIndividualOption] {
        let url = URL(string: "\(baseURL)/individuals")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch individuals"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(IndividualsResponse.self, from: data).individuals
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Unscheduled Visit

    func createUnscheduledVisit(clientIds: [String], service: String?, lat: Double? = nil, lng: Double? = nil, accuracy: Double? = nil, address: String? = nil, unlistedName: String? = nil, startTime: String? = nil, endTime: String? = nil, date: String? = nil, deliveryMode: String? = nil, secondStaffId: String? = nil) async throws -> UnscheduledVisitResponse {
        let url = URL(string: "\(baseURL)/shifts/unscheduled")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(
            UnscheduledVisitRequest(clientIds: clientIds.isEmpty ? nil : clientIds, service: service, lat: lat, lng: lng, accuracy: accuracy, address: address, unlistedName: unlistedName, startTime: startTime, endTime: endTime, date: date, deliveryMode: deliveryMode, secondStaffId: secondStaffId)
        )
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 409 {
            // Build 83 — Nick's 2026-09-21 unscheduled punch was refused with
            // this exact 409 and the app said nothing. The refusal now carries
            // the blocking visit (server v0.4.604) and surfaces as its own case.
            throw APIError.clockInConflict(data, fallback: "Failed to create unscheduled visit")
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to create unscheduled visit"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(UnscheduledVisitResponse.self, from: data)
        } catch {
            // 2xx reached: the visit is COMMITTED server-side. Never report
            // this as a failed write — see APIError.responseUnreadable.
            throw APIError.responseUnreadable(error)
        }
    }

    // MARK: - Group home shifts (card 4 of epic 6hhHw5PWcCV3pM9q, server v0.4.708)
    //
    // All data comes from the card-2 endpoints: GET /api/homes (my homes +
    // open punch + roster), POST /homes/:id/clock-in, POST /home-punches/:id/role,
    // POST /home-punches/:id/clock-out, plus the card-4 notes endpoints.
    // ONLINE-ONLY: a home punch needs the server's main-taken / overlap checks.

    /// GET /api/homes
    func fetchHomes() async throws -> HomesResponse {
        let url = URL(string: "\(baseURL)/homes")!
        var request = URLRequest(url: url)
        addAuth(&request)
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to load group homes"
            throw APIError.serverError(statusCode, errBody)
        }
        do { return try JSONDecoder().decode(HomesResponse.self, from: data) }
        catch { throw APIError.decodingError(error) }
    }

    /// GET /api/homes/:id/roster — who is on the clock right now (+ staffing
    /// summary when the server has it; nil → roster shows without green/red).
    func fetchHomeRoster(homeId: String) async throws -> HomeRosterResponse {
        let url = URL(string: "\(baseURL)/homes/\(homeId)/roster")!
        var request = URLRequest(url: url)
        addAuth(&request)
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to load roster"
            throw APIError.serverError(statusCode, errBody)
        }
        do { return try JSONDecoder().decode(HomeRosterResponse.self, from: data) }
        catch { throw APIError.decodingError(error) }
    }

    /// POST /api/homes/:id/clock-in → 201 { punch }. 409 reasons
    /// (home_punch_in_progress / visit_in_progress / main_taken) surface as
    /// APIError.conflict with the server's sentence.
    func homeClockIn(homeId: String, role: String?, clientId: String?, shiftId: Int? = nil, lat: Double? = nil, lng: Double? = nil, accuracy: Double? = nil) async throws -> HomePunch {
        let url = URL(string: "\(baseURL)/homes/\(homeId)/clock-in")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(HomeClockInRequest(role: role, clientId: clientId, shiftId: shiftId, lat: lat, lng: lng, accuracy: accuracy))
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        return try decodeHomePunch(data, response, fallback: "Failed to clock in to the home")
    }

    /// POST /api/home-punches/:id/role → 200 { punch, swappedWith }.
    func homeSwitchRole(punchId: Int, role: String, clientId: String?, swap: Bool = false) async throws -> HomePunch {
        let url = URL(string: "\(baseURL)/home-punches/\(punchId)/role")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(HomeRoleRequest(role: role, clientId: clientId, swap: swap ? true : nil))
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        return try decodeHomePunch(data, response, fallback: "Failed to switch role")
    }

    /// POST /api/home-punches/:id/clock-out → 200 { punch }. Never blocked
    /// by staffing (card 3 alerts the manager instead).
    func homeClockOut(punchId: Int, lat: Double? = nil, lng: Double? = nil, accuracy: Double? = nil) async throws -> HomePunch {
        let url = URL(string: "\(baseURL)/home-punches/\(punchId)/clock-out")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(HomeClockInRequest(role: nil, clientId: nil, shiftId: nil, lat: lat, lng: lng, accuracy: accuracy))
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        return try decodeHomePunch(data, response, fallback: "Failed to clock out of the home")
    }

    /// GET /api/home-punches/:id/notes — this punch's shift documentation.
    func fetchHomePunchNotes(punchId: Int) async throws -> HomePunchNotesResponse {
        let url = URL(string: "\(baseURL)/home-punches/\(punchId)/notes")!
        var request = URLRequest(url: url)
        addAuth(&request)
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to load shift notes"
            throw APIError.serverError(statusCode, errBody)
        }
        do { return try JSONDecoder().decode(HomePunchNotesResponse.self, from: data) }
        catch { throw APIError.decodingError(error) }
    }

    /// POST /api/home-punches/:id/notes { clientId | null, body } → { note, notes }.
    /// clientId nil = the home/shift note (floaters); a resident id = that
    /// resident's note (Main / Assisting). 403 note_locked when the late-note
    /// window after clock-out has passed.
    /// questionAnswers (build 121): the resident's visit-question answers;
    /// pass nil to leave stored answers alone (home/shift notes have none).
    func saveHomePunchNote(punchId: Int, clientId: String?, body: String, questionAnswers: [HomeNoteAnswerPayload]? = nil) async throws -> HomePunchNoteSaveResponse {
        let url = URL(string: "\(baseURL)/home-punches/\(punchId)/notes")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(HomeNoteRequest(clientId: clientId, body: body, questionAnswers: questionAnswers))
        request.timeoutInterval = 20
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 403 || statusCode == 409 || statusCode == 400 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not save the note"
            throw APIError.conflict(errBody)
        }
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not save the note"
            throw APIError.serverError(statusCode, errBody)
        }
        do { return try JSONDecoder().decode(HomePunchNoteSaveResponse.self, from: data) }
        catch { throw APIError.responseUnreadable(error) }
    }

    // MARK: - CLA daily record (build 124, server v0.4.821)
    //
    // The web dashboard's per-resident daily record for a group home
    // (/homes/:id/residents/:cid/days/:date). Same tables, same core ops as the
    // web, so a record written from the phone shows on the dashboard identically.
    // Sections: visit questions, ISP outcomes (per goal), community activities,
    // absences, nurse notes (only when the resident needs a nurse AND the
    // caller's role may write them — `canWriteNurseNotes` on the day view).

    /// GET /api/homes/:homeId/residents/:clientId/days/:date ("today" allowed).
    func homeDailyRecord(homeId: String, clientId: String, date: String = "today") async throws -> HomeDailyRecord {
        let url = URL(string: "\(baseURL)/homes/\(homeId)/residents/\(clientId)/days/\(date)")!
        var request = URLRequest(url: url)
        addAuth(&request)
        request.timeoutInterval = 20
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not load the daily record"
            throw APIError.serverError(statusCode, errBody)
        }
        do { return try JSONDecoder().decode(HomeDailyRecord.self, from: data) }
        catch { throw APIError.decodingError(error) }
    }

    /// Shared POST for the daily-record sections. 400/403/409 carry the
    /// server's human text (and `missing` question texts for answers_required).
    private func postHomeDailyRecord<Body: Encodable>(path: String, body: Body, okStatuses: Set<Int> = [200, 201], fallback: String) async throws -> Data {
        let url = URL(string: "\(baseURL)/homes/\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(body)
        request.timeoutInterval = 20
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if okStatuses.contains(statusCode) { return data }
        let err = try? JSONDecoder().decode(HomeDailyRecordError.self, from: data)
        var msg = err?.error ?? fallback
        if let missing = err?.missing, !missing.isEmpty { msg += "\n• " + missing.joined(separator: "\n• ") }
        if statusCode == 403 { throw APIError.forbidden(msg) }
        if statusCode == 400 || statusCode == 409 { throw APIError.conflict(msg) }
        throw APIError.serverError(statusCode, msg)
    }

    /// POST .../days/:date/questions { questionAnswers:[{questionId, answer}] }
    func saveHomeDailyAnswers(homeId: String, clientId: String, date: String, answers: [HomeNoteAnswerPayload]) async throws {
        struct Req: Encodable { let questionAnswers: [HomeNoteAnswerPayload] }
        _ = try await postHomeDailyRecord(path: "\(homeId)/residents/\(clientId)/days/\(date)/questions", body: Req(questionAnswers: answers), fallback: "Could not save the answers")
    }

    /// POST .../days/:date/outcomes { goalId, provided, note | why }
    func addHomeDailyOutcome(homeId: String, clientId: String, date: String, goalId: Int, provided: Bool, note: String, why: String) async throws {
        struct Req: Encodable { let goalId: Int; let provided: Bool; let note: String; let why: String }
        _ = try await postHomeDailyRecord(path: "\(homeId)/residents/\(clientId)/days/\(date)/outcomes", body: Req(goalId: goalId, provided: provided, note: note, why: why), fallback: "Could not save the outcome")
    }

    /// POST .../days/:date/activities { description }
    func addHomeDailyActivity(homeId: String, clientId: String, date: String, description: String) async throws {
        struct Req: Encodable { let description: String }
        _ = try await postHomeDailyRecord(path: "\(homeId)/residents/\(clientId)/days/\(date)/activities", body: Req(description: description), fallback: "Could not save the activity")
    }

    /// POST .../days/:date/absences { kind, startTime, endTime, reason } (same day).
    func addHomeDailyAbsence(homeId: String, clientId: String, date: String, kind: String, startTime: String, endTime: String, reason: String) async throws {
        struct Req: Encodable { let kind: String; let startDate: String; let endDate: String; let startTime: String; let endTime: String; let reason: String }
        _ = try await postHomeDailyRecord(path: "\(homeId)/residents/\(clientId)/days/\(date)/absences", body: Req(kind: kind, startDate: date, endDate: date, startTime: startTime, endTime: endTime, reason: reason), fallback: "Could not save the absence")
    }

    /// POST .../days/:date/nurse-notes { body, noteTime }
    func addHomeDailyNurseNote(homeId: String, clientId: String, date: String, body: String, noteTime: String) async throws {
        struct Req: Encodable { let body: String; let noteTime: String }
        _ = try await postHomeDailyRecord(path: "\(homeId)/residents/\(clientId)/days/\(date)/nurse-notes", body: Req(body: body, noteTime: noteTime), fallback: "Could not save the nurse note")
    }

    /// Human text for the scheduled-shift clock-in error codes (server v0.4.807).
    static func homeShiftErrorMessage(_ reason: String) -> String? {
        switch reason {
        case "shift_not_found", "shift_not_yours": return "That scheduled shift isn't on your schedule anymore. Pull to refresh."
        case "shift_already_started": return "That shift was already started — if that was you, you're already on the clock."
        case "shift_not_yet": return "Too early — you can clock in up to 2 hours before the shift starts."
        case "shift_ended": return "That shift has already ended. Use the regular Clock in on the home instead."
        case "shift_wrong_home": return "That shift is at a different home."
        case "floater_not_allowed": return "This home doesn't use the Floater role. Pick Main or Assisting."
        case "shifts_unavailable": return "Scheduled home shifts aren't available right now. Use the regular Clock in."
        default: return nil
        }
    }

    private func decodeHomePunch(_ data: Data, _ response: URLResponse, fallback: String) throws -> HomePunch {
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 409 || statusCode == 403 || statusCode == 400 || statusCode == 404 {
            let parsed = try? JSONDecoder().decode(HomePunchErrorResponse.self, from: data)
            if parsed?.reason == "main_taken" {
                throw HomePunchConflict.mainTaken(message: parsed?.error ?? fallback, staffName: parsed?.mainStaffName)
            }
            // v0.4.807 scheduled-shift codes get a client-side sentence so the
            // tap-to-clock-in path reads well even if the server text changes.
            if let reason = parsed?.reason, let msg = Self.homeShiftErrorMessage(reason) {
                throw APIError.conflict(msg)
            }
            throw APIError.conflict(parsed?.error ?? fallback)
        }
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? fallback
            throw APIError.serverError(statusCode, errBody)
        }
        do { return try JSONDecoder().decode(HomePunchEnvelope.self, from: data).punch }
        catch { throw APIError.responseUnreadable(error) }
    }

    // MARK: - Shift request (staff-requested shift, server v0.4.348)

    /// POST /api/me/shift-requests — "I worked a shift that isn't in the
    /// system" (forgot to clock in). Creates a PENDING visit awaiting manager
    /// approval; the caller routes straight into documentation on success.
    /// ONLINE-ONLY by design — never queued (a retroactive record needs the
    /// server's duplicate/overlap checks at submit time).
    func requestShift(clientId: String, service: String, date: String,
                      startTime: String, endTime: String, reason: String?,
                      shiftId: Int? = nil) async throws -> ShiftRequestResponse {
        let url = URL(string: "\(baseURL)/me/shift-requests")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(
            ShiftRequestBody(clientId: clientId, service: service, date: date,
                             startTime: startTime, endTime: endTime, reason: reason,
                             shiftId: shiftId)
        )
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Your role does not have shift requests enabled."
            throw APIError.forbidden(errBody)
        }
        if statusCode == 409 {
            // Overlap with an existing visit — the server names the conflict.
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "This overlaps an existing visit."
            throw APIError.conflict(errBody)
        }
        // 200 = idempotent replay of an identical still-pending request —
        // treated exactly like the 201 (same visit id comes back).
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to submit the shift request"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(ShiftRequestResponse.self, from: data)
        } catch {
            // 2xx reached: the pending visit is COMMITTED server-side.
            throw APIError.responseUnreadable(error)
        }
    }

    // MARK: - Missed shifts (server v0.4.505, build 71)

    /// GET /api/me/missed-shifts — my scheduled shifts that were never started
    /// and still owe a reason. ONLINE-ONLY, never cached: the list is derived
    /// server-side and a stale copy would nag about a row that a late-syncing
    /// punch already covered. A 403 means the ROLE cannot resolve missed
    /// shifts (canResolveOwnMissedShift off) — surfaced as `.forbidden` so the
    /// caller can hide the card instead of showing an empty one.
    func fetchMissedShifts() async throws -> MissedShiftsResponse {
        let url = URL(string: "\(baseURL)/me/missed-shifts")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Your role cannot resolve missed shifts."
            throw APIError.forbidden(errBody)
        }
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch missed shifts"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(MissedShiftsResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    /// POST /api/me/missed-shifts/:shiftId/resolve — "It was missed": record
    /// WHY a scheduled shift of mine was never worked. Self-scoped by the token
    /// (the staff id is never in the body). ONLINE-ONLY, never queued — the
    /// server state-checks the row (must still be a live never-started shift
    /// for me, no pending request) and a queued reason replayed hours later
    /// could land on a shift a punch has since covered. 409 = that state
    /// refusal, 403 = permission, 400 = bad reason / Other without a comment.
    func resolveMissedShift(shiftId: Int, reason: String, comment: String?) async throws -> MissedShiftResolveResponse {
        let url = URL(string: "\(baseURL)/me/missed-shifts/\(shiftId)/resolve")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(MissedShiftResolveBody(reason: reason, comment: comment))
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Your role cannot resolve missed shifts."
            throw APIError.forbidden(errBody)
        }
        if statusCode == 409 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "This shift is no longer waiting on a reason."
            throw APIError.conflict(errBody)
        }
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not record the reason."
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(MissedShiftResolveResponse.self, from: data)
        } catch {
            // 200 reached: the reason is RECORDED server-side.
            throw APIError.responseUnreadable(error)
        }
    }

    // MARK: - 2:1 second-staff verification (server v0.4.615, build 87)

    /// Who may be named as the second staff for this individual / shift /
    /// service. An EMPTY list on a 1:1 or 1:2 service is the honest answer —
    /// the picker hides itself. `service` may be a code or a description.
    func fetchTwoToOneCandidates(clientId: String?, shiftId: Int? = nil, service: String? = nil) async throws -> TwoToOneCandidatesResponse {
        var comps = URLComponents(string: "\(baseURL)/two-to-one/candidates")!
        var items: [URLQueryItem] = []
        if let c = clientId, !c.isEmpty { items.append(URLQueryItem(name: "clientId", value: c)) }
        if let s = shiftId { items.append(URLQueryItem(name: "shiftId", value: String(s))) }
        if let sv = service, !sv.isEmpty { items.append(URLQueryItem(name: "service", value: sv)) }
        comps.queryItems = items
        var request = URLRequest(url: comps.url!)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not load staff."
            throw APIError.serverError(statusCode, errBody)
        }
        do { return try JSONDecoder().decode(TwoToOneCandidatesResponse.self, from: data) }
        catch { throw APIError.decodingError(error) }
    }

    /// (Re-)request verification from a partner on MY running visit.
    /// ONLINE-ONLY: a 120-second window makes no sense replayed from a queue.
    func requestTwoToOne(visitId: String, secondStaffId: String) async throws -> ServerTwoToOneRequest {
        let url = URL(string: "\(baseURL)/visits/\(visitId)/two-to-one/request")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(TwoToOneRequestBody(secondStaffId: secondStaffId))
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 403 {
            throw APIError.forbidden((try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Not allowed.")
        }
        if statusCode == 409 {
            throw APIError.conflict((try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "That request cannot be sent right now.")
        }
        guard statusCode == 201 || statusCode == 200 else {
            throw APIError.serverError(statusCode, (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not send the request.")
        }
        do { return try JSONDecoder().decode(TwoToOneRequestResponse.self, from: data).twoToOne }
        catch { throw APIError.responseUnreadable(error) }
    }

    /// The NAMED second staff confirms from THIS phone. The server records
    /// my visit at the requester's clock-in with MY location. ONLINE-ONLY.
    /// 409 = expired / already handled / I'm still clocked in elsewhere.
    func confirmTwoToOne(requestId: Int, lat: Double? = nil, lng: Double? = nil, accuracy: Double? = nil, address: String? = nil) async throws -> TwoToOneConfirmResponse {
        let url = URL(string: "\(baseURL)/two-to-one/\(requestId)/confirm")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(ClockInRequest(lat: lat, lng: lng, accuracy: accuracy, address: address))
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 409 {
            throw APIError.clockInConflict(data, fallback: "This verification can no longer be confirmed.")
        }
        if statusCode == 403 {
            throw APIError.forbidden((try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "This verification was not addressed to you.")
        }
        guard statusCode == 200 else {
            throw APIError.serverError(statusCode, (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not confirm.")
        }
        do { return try JSONDecoder().decode(TwoToOneConfirmResponse.self, from: data) }
        catch { throw APIError.responseUnreadable(error) }   // 200 reached: the visit EXISTS
    }

    /// "I'm not here" — nothing is recorded for me; the requester is told.
    func declineTwoToOne(requestId: Int) async throws {
        let url = URL(string: "\(baseURL)/two-to-one/\(requestId)/decline")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = "{}".data(using: .utf8)
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            throw APIError.serverError(statusCode, (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not decline.")
        }
    }

    /// Cheap poll for the countdown surfaces — the same block GET /me/shifts carries.
    func fetchTwoToOneStatus() async throws -> TwoToOneVerifyPayload {
        let url = URL(string: "\(baseURL)/two-to-one/status")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 10
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            throw APIError.serverError(statusCode, "Could not read verification status")
        }
        do { return try JSONDecoder().decode(TwoToOneVerifyPayload.self, from: data) }
        catch { throw APIError.decodingError(error) }
    }

    // MARK: - Missed DAYS (📅) (server v0.4.569, Todoist 6hWwwJ8Jr64937GH)

    /// "There was no visit that day, and here's why." Mirrors the web POST
    /// /visits/missed-daily/resolve; both share the server's one state rule
    /// and one reason vocabulary.
    ///
    /// 409 = the day's state changed under us (a visit finally synced, or the
    /// reason was already recorded). The caller refreshes rather than retrying.
    ///
    /// ⚠️ There is deliberately no `createMissedDailyVisit` here. Creating the
    ///    visit reuses `startUnscheduledVisit` (POST /shifts/unscheduled with
    ///    date + startTime + endTime), which this app already ships and which
    ///    independently enforces manual-time-only, individual visibility and
    ///    the backdate window. A second creator would be a second set of
    ///    validations to keep in step.
    func resolveMissedDaily(clientId: String, service: String, date: String,
                            reason: String, comment: String?) async throws -> MissedDailyResolveResponse {
        let url = URL(string: "\(baseURL)/me/missed-daily/resolve")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONEncoder().encode(
            MissedDailyResolveBody(clientId: clientId, service: service, date: date,
                                   reason: reason, comment: comment))
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 403 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Your role cannot resolve missed visits."
            throw APIError.forbidden(errBody)
        }
        if statusCode == 409 {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "That day is no longer waiting on a reason."
            throw APIError.conflict(errBody)
        }
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not record the reason."
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(MissedDailyResolveResponse.self, from: data)
        } catch {
            // 200 reached: the reason is RECORDED server-side.
            throw APIError.responseUnreadable(error)
        }
    }

    // MARK: - Shifts (full response)

    func fetchShiftsResponse() async throws -> ShiftsResponse {
        let url = URL(string: "\(baseURL)/me/shifts")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch shifts"
            throw APIError.serverError(statusCode, errBody)
        }

        do {
            let decoded = try JSONDecoder().decode(ShiftsResponse.self, from: data)
            // Build 58 — publish the role's shift-request window to the sheet.
            // Build 62 — and the manual-entry back-date window to the
            // unscheduled sheet's Date picker.
            await MainActor.run {
                ShiftRequestPolicy.shared.update(from: decoded)
                ManualEntryPolicy.shared.update(from: decoded)
            }
            return decoded
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Diagnostic Logs (F3)

    func submitLogs(entries: [[String: String]]) async throws {
        let url = URL(string: "\(baseURL)/logs")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: ["entries": entries])
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 || statusCode == 201 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to submit logs"
            throw APIError.serverError(statusCode, errBody)
        }
    }

    // MARK: - Push notifications (build 115, evv-poc v0.4.702)

    /// Register this phone's APNs token for the signed-in staff member.
    func registerPushToken(_ deviceToken: String, environment: String, bundleId: String) async throws {
        let url = URL(string: "\(baseURL)/me/push-token")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "token": deviceToken, "environment": environment, "bundleId": bundleId,
        ])
        request.timeoutInterval = 15
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not register for notifications."
            throw APIError.serverError(statusCode, errBody)
        }
    }

    /// Sign-out: remove this phone's token using the OUTGOING session's bearer.
    /// Deliberately bypasses performRequest — a 401 here (session already
    /// expired) must not trigger a refresh or a second "session ended" signal.
    /// Best effort; never throws.
    func removePushToken(_ deviceToken: String, bearer: String) async {
        guard let url = URL(string: "\(baseURL)/me/push-token/remove"),
              let body = try? JSONSerialization.data(withJSONObject: ["token": deviceToken]) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // ALWAYS the captured outgoing bearer — never the live token, which
        // may already belong to the NEXT user if they signed in quickly.
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        request.timeoutInterval = 10
        _ = try? await sendStamped(request)
    }

    // MARK: - Helpers

    // MARK: - Staff Documents (compliance vault — live only, never queued)

    func fetchMyDocuments() async throws -> [StaffDocumentSlot] {
        let url = URL(string: "\(baseURL)/me/documents")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch documents"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(StaffDocumentsResponse.self, from: data).documents
        } catch {
            throw APIError.decodingError(error)
        }
    }

    func uploadStaffDocument(typeId: Int, fileData: Data, filename: String, mimeType: String) async throws -> StaffDocumentUploadResponse {
        let url = URL(string: "\(baseURL)/me/documents/\(typeId)/upload")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        addAuth(&request)
        request.timeoutInterval = 60

        let boundary = "evv-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(fileData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        request.httpBody = body

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Upload failed"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(StaffDocumentUploadResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // v0.4.368 — dispute an AI rejection: "This is the right document."
    // Never self-accepts; the doc lands in the HR review queue (needs_review).
    func disputeStaffDocument(docId: Int, note: String?) async throws -> StaffDocumentUploadResponse {
        try await postStaffDocAction(path: "/me/documents/\(docId)/dispute",
                                     body: ["note": note ?? ""])
    }

    // v0.4.368 — confirm/fix an AI-read expiration. action "confirm" keeps the
    // AI date; expiresOn (YYYY-MM-DD) fixes it — earlier accepts freely, later
    // routes to HR review (the server decides; we just show its message).
    func confirmStaffDocumentExpiration(docId: Int, action: String?, expiresOn: String?) async throws -> StaffDocumentUploadResponse {
        var body: [String: String] = [:]
        if let action = action { body["action"] = action }
        if let expiresOn = expiresOn { body["expiresOn"] = expiresOn }
        return try await postStaffDocAction(path: "/me/documents/\(docId)/confirm-expiration", body: body)
    }

    private func postStaffDocAction(path: String, body: [String: String]) async throws -> StaffDocumentUploadResponse {
        let url = URL(string: "\(baseURL)\(path)")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        addAuth(&request)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Request failed"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(StaffDocumentUploadResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - Work tab (v0.4.273 — online-only, never queued)

    func fetchWorkTodos() async throws -> WorkTodosResponse {
        let url = URL(string: "\(baseURL)/me/todos")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch to-dos"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(WorkTodosResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    /// Toggle a REAL to-do (kind "todo"). Auto items are never toggleable —
    /// they clear by doing the underlying work. ONLINE-ONLY by design: callers
    /// must never enqueue this into the offline queue.
    func toggleTodo(id: Int) async throws -> Bool {
        let url = URL(string: "\(baseURL)/todos/\(id)/toggle")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not update the to-do"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(ToggleTodoResponse.self, from: data).done
        } catch {
            throw APIError.decodingError(error)
        }
    }

    // MARK: - eMAR (v0.4.274 — online-only, NEVER queued)

    /// Seizure Log card payload (build 128 / server v0.4.839). An older server
    /// without the route answers 404 → treated as "not enabled" so the card
    /// stays hidden instead of erroring.
    func fetchSeizureLogInfo() async throws -> SeizureLogInfo {
        let url = URL(string: "\(baseURL)/me/seizure-log")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 404 {
            return SeizureLogInfo(enabled: false, webPath: nil, logsPath: nil, clients: [])
        }
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch seizure log"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(SeizureLogInfo.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    /// Due meds + PRN meds for the authenticated staff member — the same
    /// dueMedsForStaff payload the web My Day renders.
    func fetchDueMedications() async throws -> MedicationsResponse {
        let url = URL(string: "\(baseURL)/me/medications")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        addAuth(&request)
        request.timeoutInterval = 15

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Failed to fetch medications"
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(MedicationsResponse.self, from: data)
        } catch {
            throw APIError.decodingError(error)
        }
    }

    /// Record a due administration (given / refused / held).
    /// A reason is required for refused/held — enforced server-side.
    /// "Missed" is NOT a manual action (build 41 / server v0.4.315): missed is
    /// automatic — the server flips an untouched slot when its window closes
    /// and refuses a hand-picked missed with a 400.
    /// ⚠️ ONLINE-ONLY by design: callers must never enqueue this into the
    /// offline queue — a med recorded at sync time instead of administration
    /// time is a compliance problem, and a stale due list on a second device
    /// is a double-dose risk.
    func recordMedAdministration(id: Int, action: String, notes: String?) async throws -> Bool {
        let url = URL(string: "\(baseURL)/emar/administrations/\(id)/record")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.timeoutInterval = 15
        var body: [String: Any] = ["action": action]
        if let notes = notes, !notes.isEmpty { body["notes"] = notes }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not record the administration"
            // 🔒 build 33 — 409 is the GIVE-WINDOW refusal (server v0.4.295,
            //    emar-core.recordAdministration). Surface it as .conflict like
            //    every other route in this client so callers can branch on the
            //    rule instead of string-matching a generic "Server error
            //    (409)" prefix. The body carries the server's own prose, which
            //    is what the record sheet shows verbatim.
            if statusCode == 409 { throw APIError.conflict(errBody) }
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(RecordAdministrationResponse.self, from: data).late ?? false
        } catch {
            throw APIError.decodingError(error)
        }
    }

    /// Record a PRN (as-needed) administration. Reason required; result optional.
    /// ⚠️ ONLINE-ONLY — same rule as recordMedAdministration.
    func recordPrnAdministration(clientId: String, medicationId: Int, reason: String, result: String?, notes: String?) async throws {
        let url = URL(string: "\(baseURL)/individuals/\(clientId)/emar/prn")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.timeoutInterval = 15
        var body: [String: Any] = ["medication_id": medicationId, "prn_reason": reason]
        if let result = result, !result.isEmpty { body["prn_result"] = result }
        if let notes = notes, !notes.isEmpty { body["notes"] = notes }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not record the PRN administration"
            throw APIError.serverError(statusCode, errBody)
        }
    }

    /// build 72 / server v0.4.533 — CORRECT a recorded (or auto-missed)
    /// administration (Todoist 6hWcVX84mgjMCvMH). A thin call onto the same
    /// emar-core engine the web MAR grid uses:
    ///   • `notes` (the correction reason) is REQUIRED — and it is internal:
    ///     the server writes it to the audit log and never renders it on the
    ///     MAR or returns it in any payload.
    ///   • `givenAt` is REQUIRED for a correction to "given" — the ACTUAL time
    ///     the medication was administered (sent as ISO-8601 with offset; the
    ///     server refuses a future time or one off the dose's date).
    ///   • 403 → `.forbidden` (role has no flag, or the dose is outside the
    ///     role's hours window — the server's prose says which).
    ///   • 409 → `.conflict` (the record changed under us: superseded by
    ///     another correction, or a live pending row) — callers refresh.
    ///   • 200 with an unreadable body = COMMITTED (`responseUnreadable`).
    /// ⚠️ ONLINE-ONLY, NEVER queued: a replayed correction against a slot
    /// whose state moved is exactly what the 409s exist to refuse.
    func correctMedAdministration(id: Int, action: String, notes: String, givenAt: Date?, onBehalfStaffId: String? = nil) async throws -> CorrectAdministrationResponse {
        let url = URL(string: "\(baseURL)/emar/administrations/\(id)/correct")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        addAuth(&request)
        request.timeoutInterval = 15
        var givenAtString: String? = nil
        if let g = givenAt {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            f.timeZone = TimeZone(identifier: "America/New_York")
            givenAtString = f.string(from: g)
        }
        let behalf = onBehalfStaffId?.trimmingCharacters(in: .whitespacesAndNewlines)
        request.httpBody = try JSONEncoder().encode(CorrectAdministrationBody(action: action, notes: notes, given_at: givenAtString, on_behalf_staff_id: (behalf?.isEmpty == false) ? behalf : nil))

        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            let errBody = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "Could not correct the record"
            if statusCode == 409 { throw APIError.conflict(errBody) }
            if statusCode == 403 { throw APIError.forbidden(errBody) }
            throw APIError.serverError(statusCode, errBody)
        }
        do {
            return try JSONDecoder().decode(CorrectAdministrationResponse.self, from: data)
        } catch {
            throw APIError.responseUnreadable(error)
        }
    }

    // MARK: - Cookbook passthrough (Recipe Inbox, 2026-12-25)

    /// Authenticated round-trip for the isolated CookbookAPI client
    /// (Services/CookbookAPI.swift). Inherits bearer + 401 refresh/sign-out
    /// handling + build stamping + idempotent-GET transient retry; returns
    /// the raw body and status so CookbookAPI owns all cookbook mapping.
    /// Never used for EVV records and never queued offline.
    func cookbookRoundTrip(_ original: URLRequest) async throws -> (Data, Int) {
        var request = original
        addAuth(&request)
        let (data, response) = try await performRequest(request)
        try checkAuth(response, data: data)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func addAuth(_ request: inout URLRequest) {
        if let token = token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
    }

    /// CENTRAL 401 HANDLING (build 46) — inherited by every authenticated
    /// call because they all funnel through here. On a 401:
    ///   1. Attempt ONE token refresh (single-flight — parallel 401s share it).
    ///   2. If the token was actually replaced, retry the original request
    ///      once with the new token. A 401 means the server refused the
    ///      request before evaluating it, so the retry can never double-write.
    ///   3. If the refresh failed or the retry still 401s, the session is
    ///      over: post .evvSessionExpired (AppState signs out cleanly —
    ///      queued punches survive) and return the 401 so the caller's
    ///      checkAuth throws the human-copy error.
    /// EXEMPT: requests with no Authorization header (login endpoints — their
    /// 401 means "wrong credentials", not "dead session") and the refresh
    /// call itself (must never recurse).
    private func performRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let (data, response) = try await transportRequest(request)
        guard (response as? HTTPURLResponse)?.statusCode == 401,
              let authHeader = request.value(forHTTPHeaderField: "Authorization"),
              let path = request.url?.path,
              !path.hasSuffix("/token/refresh")
        else { return (data, response) }

        let failedToken = authHeader.hasPrefix("Bearer ") ? String(authHeader.dropFirst(7)) : authHeader
        if await refreshAfter401(failedToken: failedToken), let newToken = token {
            var retry = request
            retry.setValue("Bearer \(newToken)", forHTTPHeaderField: "Authorization")
            // A transport failure here throws .networkError — correct: the
            // caller queues/retains, and the session is NOT declared dead on
            // a flaky connection.
            let (retryData, retryResponse) = try await transportRequest(retry)
            if (retryResponse as? HTTPURLResponse)?.statusCode != 401 {
                return (retryData, retryResponse)
            }
            announceSessionEnded(path: path, data: retryData)
            return (retryData, retryResponse)
        }

        announceSessionEnded(path: path, data: data)
        return (data, response)
    }

    /// Single-flight refresh triggered by a 401. Returns true only when the
    /// stored token was actually REPLACED with one newer than the credential
    /// that just failed — a refresh that itself 401s (revoked/expired token)
    /// leaves the old token in place and returns false, so the caller goes
    /// straight to session-ended instead of replaying a dead credential.
    private func refreshAfter401(failedToken: String) async -> Bool {
        // Someone else already refreshed since this request was signed.
        if let current = token, current != failedToken { return true }
        var waited = 0
        while refreshingAfter401 && waited < 200 { // cap ~20s (refresh timeout is 15s)
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
            if let current = token, current != failedToken { return true }
        }
        if let current = token, current != failedToken { return true }
        refreshingAfter401 = true
        defer { refreshingAfter401 = false }
        let before = token
        await refreshToken()
        return token != nil && token != before
    }

    /// The session is over: log the server's developer copy (never shown to
    /// the user) and tell AppState to sign out cleanly.
    private func announceSessionEnded(path: String, data: Data) {
        let serverReason = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error ?? "no reason given"
        DiagnosticLogger.shared.logAPI("401 on \(path) survived token refresh — session ended (server said: \(serverReason))")
        NotificationCenter.default.post(name: .evvSessionExpired, object: nil,
                                        userInfo: ["reason": serverReason])
    }

    /// One transport call with a single retry on transient cancellation.
    /// (Pre-build-46 this WAS performRequest — the 401 handling now wraps it.)
    ///
    /// Build 82 — TRANSIENT-ERROR RETRY FOR IDEMPOTENT REQUESTS. When the app
    /// is suspended iOS tears down its TCP connections; the first request
    /// after foregrounding then fails with NSURLErrorNetworkConnectionLost
    /// (-1005) and the immediate retry succeeds (Nick's diagnostic, mobile_logs
    /// id 7, 2026-09-21: "Connection error: The network connection was lost."
    /// followed IN THE SAME SECOND by "Loaded 1 individuals from server").
    /// Every GET (and the token refresh) is safe to replay, so those retry
    /// here — up to `maxTransientRetries` with a short backoff — BEFORE the
    /// error can reach any caller, let alone a screen. Non-idempotent writes
    /// (clock-in/out, notes, …) are NOT retried here: the offline queue owns
    /// them (it retains + replays under the server's idempotency check), and
    /// a blind transport replay of a POST could double-write.
    private static let maxTransientRetries = 2

    /// URLError codes that mean "the pipe broke / never opened", i.e. the
    /// server cannot have acted on the request and a moment later it is very
    /// likely to work. `.timedOut` is included but only retried once (see
    /// `transientRetryBudget`) because each attempt already costs the full
    /// timeoutInterval.
    private static let transientURLErrorCodes: Set<URLError.Code> = [
        .networkConnectionLost, .timedOut, .cannotConnectToHost, .cannotFindHost,
        .dnsLookupFailed, .notConnectedToInternet, .secureConnectionFailed,
        .resourceUnavailable,
    ]

    /// True for requests whose replay is side-effect free on the server.
    private static func isIdempotent(_ request: URLRequest) -> Bool {
        let method = (request.httpMethod ?? "GET").uppercased()
        if method == "GET" || method == "HEAD" { return true }
        // The sliding-session refresh is a POST but replaying it only mints
        // another token for the same session — safe, and it is exactly the
        // call that fires first on foreground resume (handleSceneActive).
        if let path = request.url?.path, path.hasSuffix("/token/refresh") { return true }
        return false
    }

    /// How many transient retries this error is allowed on an idempotent
    /// request (0 = not transient / not retried).
    private static func transientRetryBudget(for error: Error) -> Int {
        guard let urlError = error as? URLError, transientURLErrorCodes.contains(urlError.code) else { return 0 }
        return urlError.code == .timedOut ? 1 : maxTransientRetries
    }

    /// Single choke point for every network round-trip (build 100, forced-update
    /// gate): stamps X-EVV-App-Build so the server knows exactly which build is
    /// calling (the CFNetwork User-Agent "EVVMobile/<build>" is a fallback),
    /// and hands every response to AppUpdateGate, which reads the
    /// X-EVV-App-Update header the server (v0.4.649+) puts on all /api replies.
    private func sendStamped(_ original: URLRequest) async throws -> (Data, URLResponse) {
        var request = original
        request.setValue(String(AppUpdateGate.currentBuild), forHTTPHeaderField: "X-EVV-App-Build")
        let (data, response) = try await URLSession.shared.data(for: request)
        AppUpdateGate.observe(response)
        return (data, response)
    }

    private func transportRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let idempotent = Self.isIdempotent(request)
        let label = "\(request.httpMethod ?? "GET") \(request.url?.path ?? "?")"
        var attempt = 0
        while true {
            do {
                return try await sendStamped(request)
            } catch let error as URLError where error.code == .cancelled {
                // Retry once after a brief pause — cancellations are often
                // transient (structured-task teardown, network path change).
                try? await Task.sleep(nanoseconds: 300_000_000) // 0.3 s
                do {
                    return try await sendStamped(request)
                } catch {
                    throw APIError.networkError(error)
                }
            } catch is CancellationError {
                try? await Task.sleep(nanoseconds: 300_000_000)
                do {
                    return try await sendStamped(request)
                } catch {
                    throw APIError.networkError(error)
                }
            } catch {
                let budget = idempotent ? Self.transientRetryBudget(for: error) : 0
                guard attempt < budget else {
                    if budget > 0 {
                        DiagnosticLogger.shared.logAPI("Transient failure on \(label) persisted after \(attempt) retr\(attempt == 1 ? "y" : "ies"): \(error.localizedDescription)")
                    }
                    throw APIError.networkError(error)
                }
                attempt += 1
                // Keep the evidence — this log line is how the resume pattern
                // was found in the first place. Category stays `api`.
                DiagnosticLogger.shared.logAPI("Transient failure on \(label) (\((error as? URLError)?.code.rawValue ?? 0)): \(error.localizedDescription) — retrying \(attempt)/\(budget)")
                // 0.5 s, then 1.0 s.
                try? await Task.sleep(nanoseconds: UInt64(500_000_000) * UInt64(attempt))
            }
        }
    }

    private func checkAuth(_ response: URLResponse, data: Data) throws {
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        if statusCode == 401 {
            // performRequest already tried a refresh + retry and announced the
            // session end. The raw server string ("Unknown staff id", "Token
            // revoked", …) is developer copy — it goes to the diagnostic log,
            // NEVER to a caregiver's screen (the v0.4.321 lesson).
            if let raw = (try? JSONDecoder().decode(APIErrorResponse.self, from: data))?.error {
                DiagnosticLogger.shared.logAPI("401 body: \(raw)")
            }
            throw APIError.unauthorized("Your session ended — please sign in again.")
        }
    }
}
