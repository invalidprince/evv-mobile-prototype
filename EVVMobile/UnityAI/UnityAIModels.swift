import Foundation

// Unity AI (2027-01-01) — wire models for the dashboard's /ai router (evv-poc
// ai-chat.js + agent-chat.js + agent-proposals.js + agent-events.js). These mirror
// what public/js/ai-assistant.js consumes so the phone renders the SAME agent
// run the dashboard does. Nothing here is a second API; it is the same one.
//
// Everything is decoded leniently (JSONValue for free-form payloads, optional
// fields everywhere) because the server adds fields over time and a missing key
// must never turn a good answer into a decoding error on the phone.

/// Minimal dynamic JSON value so event payloads / proposal previews can be shown
/// without a rigid schema.
enum JSONValue: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let b = try? c.decode(Bool.self) { self = .bool(b); return }
        if let n = try? c.decode(Double.self) { self = .number(n); return }
        if let s = try? c.decode(String.self) { self = .string(s); return }
        if let a = try? c.decode([JSONValue].self) { self = .array(a); return }
        if let o = try? c.decode([String: JSONValue].self) { self = .object(o); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value")
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    var doubleValue: Double? { if case .number(let n) = self { return n }; return nil }
    var arrayValue: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    var objectValue: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }

    /// Human-readable rendering for preview fields (objects/arrays become compact JSON).
    var displayText: String {
        switch self {
        case .string(let s): return s
        case .number, .bool: return stringValue ?? ""
        case .null: return "—"
        case .array(let a): return a.map { $0.displayText }.joined(separator: ", ")
        case .object:
            if let data = try? JSONEncoder().encode(self), let s = String(data: data, encoding: .utf8) { return s }
            return "{…}"
        }
    }
}

// MARK: - Conversations

struct UAConversation: Codable, Identifiable, Equatable {
    let id: Int
    var title: String?
    var created_at: String?
    var updated_at: String?
}

struct UAConversationsResponse: Codable {
    let conversations: [UAConversation]
}

struct UAConversationCreateResponse: Codable {
    let conversation: UAConversation
}

struct UAAttachment: Codable, Equatable {
    let id: Int?
    let filename: String?
    let mime: String?
}

struct UAMessage: Codable, Identifiable, Equatable {
    let id: Int?
    let role: String
    let content: String
    let created_at: String?
    let attachments: [UAAttachment]?
    /// Optional server split (2027-01-01): the user-facing answer and the audit
    /// tail (Plan / What I did / Sources). Absent on older servers/messages —
    /// then the client splits `content` on the details marker / legacy headings.
    let answer: String?
    let details: String?

    init(id: Int?, role: String, content: String, created_at: String? = nil, attachments: [UAAttachment]? = nil,
         answer: String? = nil, details: String? = nil) {
        self.id = id
        self.role = role
        self.content = content
        self.created_at = created_at
        self.attachments = attachments
        self.answer = answer
        self.details = details
    }

    // Messages coming straight off a chat reply carry no id; synthesize a stable one.
    var stableID: String { id.map { "m\($0)" } ?? "m-\(role)-\(content.hashValue)" }

    /// Transcript text: when the server sent `answer`, rebuild "answer + marker +
    /// details" so the view splits it deterministically; else the raw content.
    var displayContent: String {
        if let a = answer, !a.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return UnityAnswerSplit.compose(answer: a, details: details)
        }
        return content
    }
}

/// Payload of a run's `final` event. `answer`/`details` are optional (newer servers).
struct UAFinalEvent: Codable, Equatable {
    let text: String?
    let answer: String?
    let details: String?
    let error: String?

    init(text: String? = nil, answer: String? = nil, details: String? = nil, error: String? = nil) {
        self.text = text; self.answer = answer; self.details = details; self.error = error
    }

    init(payload: JSONValue?) {
        self.init(text: payload?["text"]?.stringValue, answer: payload?["answer"]?.stringValue,
                  details: payload?["details"]?.stringValue, error: payload?["error"]?.stringValue)
    }

    /// Text for the transcript (nil when the final event carried no answer).
    var displayContent: String? {
        if let a = answer, !a.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return UnityAnswerSplit.compose(answer: a, details: details)
        }
        if let t = text, !t.isEmpty { return t }
        return nil
    }
}

struct UAMessagesResponse: Codable {
    let conversation: UAConversation?
    let messages: [UAMessage]
}

// MARK: - Chat

/// POST /ai/chat reply. 200 ⇒ `message` is present (run finished within the fast
/// window, or a non-agent user). 202 ⇒ `run_id` only; poll the run.
struct UAChatResponse: Codable {
    let conversation_id: Int?
    let message: UAMessage?
    let is_new: Bool?
    let title: String?
    let agent: Bool?
    let run: UARun?
    let run_id: Int?
    let status: String?
    let proposals: [UAProposal]?
    let error: String?
}

// MARK: - Runs & events

struct UARunUsage: Codable, Equatable {
    let model_calls: Int?
    let tool_calls: Int?
}

struct UARun: Codable, Identifiable, Equatable {
    let id: Int
    let conversation_id: Int?
    let status: String
    let plan: JSONValue?
    let error: String?
    let cancel_requested: Bool?
    let usage: UARunUsage?
    let step_count: Int?
    let write_count: Int?
    let created_at: String?
    let finished_at: String?
    let mine: Bool?

    static let terminalStatuses: Set<String> = ["succeeded", "failed", "cancelled", "expired"]
    static let parkedStatuses: Set<String> = ["waiting_input", "waiting_confirmation"]

    var isTerminal: Bool { UARun.terminalStatuses.contains(status) }
    var isParked: Bool { UARun.parkedStatuses.contains(status) }
    /// The dashboard stops polling at terminal OR parked states.
    var pollingShouldStop: Bool { isTerminal || isParked }
}

struct UARunResponse: Codable {
    let run: UARun
}

struct UARunsResponse: Codable {
    let runs: [UARun]
}

struct UARunEvent: Codable, Identifiable, Equatable {
    let seq: Int
    let type: String
    let payload: JSONValue?
    let created_at: String?
    var id: Int { seq }
}

struct UARunEventsResponse: Codable {
    let run: UARun?
    let events: [UARunEvent]
    let next_after: Int?
    let has_more: Bool?
}

struct UACancelResponse: Codable {
    let ok: Bool?
    let run: UARun?
}

// MARK: - Proposals

struct UAProposalPreview: Codable, Equatable {
    let summary: String?
    let fields: JSONValue?      // array of [key, value] pairs (dashboard shape)
    let diff: [UAProposalDiff]?
    let rows: [UAProposalRow]?
    let sideEffects: [String]?

    /// Preview fields as ordered (label, value) pairs, tolerant of either
    /// `[[k, v], …]` or `{k: v}` shapes.
    var fieldPairs: [(String, String)] {
        guard let fields = fields else { return [] }
        if let arr = fields.arrayValue {
            return arr.compactMap { item in
                if let pair = item.arrayValue, pair.count >= 2 {
                    return (pair[0].displayText, pair[1].displayText)
                }
                if let obj = item.objectValue, let k = obj["label"]?.stringValue ?? obj["key"]?.stringValue {
                    return (k, obj["value"]?.displayText ?? "")
                }
                return nil
            }
        }
        if let obj = fields.objectValue {
            return obj.keys.sorted().map { ($0, obj[$0]?.displayText ?? "") }
        }
        return []
    }
}

struct UAProposalDiff: Codable, Equatable {
    let field: String?
    let from: JSONValue?
    let to: JSONValue?
}

struct UAProposalRow: Codable, Equatable {
    let date: String?
    let individual: String?
    let service: String?
    let units: JSONValue?
    let visit: JSONValue?
}

struct UAProposalResult: Codable, Equatable {
    let evidence: String?
    let message: String?
    let link: String?
    let error: String?
}

struct UAProposal: Codable, Identifiable, Equatable {
    let proposal_id: Int
    let run_id: Int?
    let action: String?
    let label: String?
    let `class`: String?
    let preview: UAProposalPreview?
    let escalated_because: [String]?
    let status: String
    let button_only: Bool?
    let undo_until: String?
    let undo_of: Int?
    let result: UAProposalResult?

    var id: Int { proposal_id }
    var isPending: Bool { status == "pending" }
    var isRoutine: Bool { `class` == "W1" }
    var title: String { label ?? action ?? "Proposed action" }
}

/// GET /ai/proposals/:id — mints a FRESH confirmation nonce every time.
struct UAProposalFetchResponse: Codable {
    let proposal: UAProposal
    let confirm_nonce: String?
}

struct UAProposalsForRunResponse: Codable {
    let proposals: [UAProposal]
    let mine: Bool?
}

/// POST /ai/proposals/:id/{confirm,reject,undo}
struct UAProposalActionResponse: Codable {
    let proposal: UAProposal?
    let undo: UAProposal?
    let run_resumed: Bool?
    let run_parked: Bool?
    let run_id: Int?
    let error: String?
    let message: String?
}

/// Generic error body `{ error, message?, run_id?, status? }`.
struct UAErrorBody: Codable {
    let error: String?
    let message: String?
    let run_id: Int?
    let status: String?
    let retry_after: Int?
}
