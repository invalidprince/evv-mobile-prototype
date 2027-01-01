import Foundation

// Unity AI (2027-01-01) — the dashboard session the phone's /ai calls ride on.
//
// The Unity Assistant lives on the dashboard router (`/ai/*`, cookie `evv_session`),
// not on the mobile bearer API (`/api/*`). Rather than invent a parallel auth path,
// the app reuses the EXISTING handoff the "open in portal" buttons already use:
//
//   1. POST /api/web-session/handoff  (bearer)  → { path: "/auth/handoff?token=…" }
//   2. GET  <portal>/auth/handoff?token=…        → Set-Cookie: evv_session (normal SSO
//      session, authority re-resolved server-side from ADMIN_EMAILS + the live staff
//      row) and a 302 to `next` that we deliberately do NOT follow.
//
// From then on every /ai request goes through a private URLSession whose cookie jar
// holds that session. An unauthenticated /ai call answers 302 → /login (never JSON),
// so redirects are disabled and any 3xx is treated as "web session missing": mint a
// fresh one (once) and retry. The bearer token itself is never sent to /ai, and no
// model keys live on the device — the server owns the model, the tools and the
// permission check (canUseUnityAgent) exactly as it does for the web dashboard.

enum UnityWebSessionError: LocalizedError {
    case notSignedIn
    case handoffFailed(String)
    case sessionRejected
    case offline(Error)
    case http(Int, UAErrorBody?, String)
    case decoding(Error, String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "You're signed out. Sign in with Google to use Unity AI."
        case .handoffFailed(let why): return "Couldn't open your Unity session: \(why)"
        case .sessionRejected: return "Your Unity session was rejected by the server. Sign out and back in."
        case .offline: return "You appear to be offline. Check your connection and try again."
        case .http(let code, let body, let raw):
            if let m = body?.message, !m.isEmpty { return m }
            if let e = body?.error, !e.isEmpty { return UnityWebSessionError.humanize(e, code: code) }
            return raw.isEmpty ? "Server error (\(code))." : "Server error (\(code)): \(raw.prefix(200))"
        case .decoding(_, let raw):
            return "Unity answered, but the reply couldn't be read (\(raw.prefix(120)))."
        }
    }

    /// Map the router's error codes to something a person can act on.
    static func humanize(_ code: String, code status: Int) -> String {
        switch code {
        case "not_found": return "That conversation is gone — start a new chat."
        case "run_active": return "Unity is still working on your last message. Stop it first or wait for it to finish."
        case "budget_exhausted", "rate_limited": return "Unity has hit its usage budget for now. Try again later."
        case "paused", "unconfigured", "agent_paused": return "Unity is paused or not configured on this server."
        case "stale_confirmation": return "That confirmation expired. Review the action and confirm again."
        case "not_mine": return "Only the person who started this run can act on it."
        case "forbidden": return "You don't have permission to use Unity AI."
        default: return "\(code) (HTTP \(status))"
        }
    }

    var isSessionProblem: Bool {
        switch self {
        case .notSignedIn, .sessionRejected: return true
        default: return false
        }
    }
}

/// URLSession delegate that refuses to follow redirects so a 302 → /login is visible.
final class UnityNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

actor UnityWebSession {
    static let shared = UnityWebSession()

    private let portalBaseURL: String
    private let api: APIClient
    private let session: URLSession
    private(set) var hasSession = false
    private var mintInFlight: Task<Void, Error>?

    init(portalBaseURL: String = APIClient.shared.portalBaseURL, api: APIClient = .shared) {
        self.portalBaseURL = portalBaseURL
        self.api = api
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieAcceptPolicy = .always
        cfg.httpShouldSetCookies = true
        cfg.timeoutIntervalForRequest = 60
        cfg.waitsForConnectivity = false
        self.session = URLSession(configuration: cfg, delegate: UnityNoRedirectDelegate(), delegateQueue: nil)
    }

    nonisolated var portalURL: URL { URL(string: portalBaseURL)! }

    // MARK: Session lifecycle

    /// Drop the dashboard cookie (sign-out). The bearer is handled by AppState.
    func reset() {
        hasSession = false
        session.configuration.httpCookieStorage?.cookies?.forEach { session.configuration.httpCookieStorage?.deleteCookie($0) }
    }

    /// Mint (or re-mint) the dashboard session from the current bearer.
    func ensureSession(force: Bool = false) async throws {
        if hasSession && !force { return }
        if let inflight = mintInFlight {
            try await inflight.value
            return
        }
        let t = Task<Void, Error> { [self] in
            try await self.mint()
        }
        mintInFlight = t
        defer { mintInFlight = nil }
        try await t.value
    }

    private func mint() async throws {
        let path: String
        do {
            path = try await api.webHandoffPath(next: "/")
        } catch let e as APIError {
            switch e {
            case .unauthorized: throw UnityWebSessionError.notSignedIn
            case .networkError(let inner): throw UnityWebSessionError.offline(inner)
            default: throw UnityWebSessionError.handoffFailed(e.localizedDescription)
            }
        } catch {
            throw UnityWebSessionError.handoffFailed(error.localizedDescription)
        }
        guard let url = URL(string: portalBaseURL + path) else {
            throw UnityWebSessionError.handoffFailed("bad handoff path")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("application/json, text/html", forHTTPHeaderField: "Accept")
        let (_, resp): (Data, URLResponse)
        do {
            (_, resp) = try await session.data(for: req)
        } catch {
            throw UnityWebSessionError.offline(error)
        }
        guard let http = resp as? HTTPURLResponse else { throw UnityWebSessionError.handoffFailed("no response") }
        // Success is a 302 to `next` with Set-Cookie; a 302 to /login (token used /
        // expired) or a 4xx means the server would not seat us.
        let location = http.value(forHTTPHeaderField: "Location") ?? ""
        let seated = (200..<400).contains(http.statusCode) && !location.contains("/login")
        let haveCookie = (session.configuration.httpCookieStorage?.cookies(for: portalURL) ?? [])
            .contains { $0.name == "evv_session" }
        guard seated, haveCookie else {
            hasSession = false
            throw UnityWebSessionError.sessionRejected
        }
        hasSession = true
    }

    // MARK: Requests

    struct Response {
        let status: Int
        let data: Data
        let headers: [AnyHashable: Any]
    }

    /// Perform an /ai request with the dashboard cookie. One silent re-mint on a
    /// redirect (session missing/expired); anything else surfaces as-is.
    func request(_ method: String, _ path: String, body: Encodable? = nil,
                 query: [URLQueryItem] = [], retrying: Bool = true) async throws -> Response {
        try await ensureSession()
        var comps = URLComponents(string: portalBaseURL + path)!
        if !query.isEmpty { comps.queryItems = query }
        var req = URLRequest(url: comps.url!)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("EVVMobile-UnityAI \(AppEnvironment.versionLabel)", forHTTPHeaderField: "X-Unity-Client")
        if let body = body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(AnyEncodable(body))
        }
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw UnityWebSessionError.offline(error)
        }
        guard let http = resp as? HTTPURLResponse else { throw UnityWebSessionError.handoffFailed("no response") }
        if (300..<400).contains(http.statusCode) {
            // Not JSON, not ours: the SSO gate bounced us. Re-seat once.
            hasSession = false
            if retrying {
                try await ensureSession(force: true)
                return try await request(method, path, body: body, query: query, retrying: false)
            }
            throw UnityWebSessionError.sessionRejected
        }
        return Response(status: http.statusCode, data: data, headers: http.allHeaderFields)
    }

    /// Decode a 2xx JSON body; turn other statuses into `.http` with the parsed error.
    nonisolated func decode<T: Decodable>(_ type: T.Type, from r: Response) throws -> T {
        guard (200..<300).contains(r.status) else {
            let body = try? JSONDecoder().decode(UAErrorBody.self, from: r.data)
            throw UnityWebSessionError.http(r.status, body, String(data: r.data, encoding: .utf8) ?? "")
        }
        do {
            return try JSONDecoder().decode(T.self, from: r.data)
        } catch {
            throw UnityWebSessionError.decoding(error, String(data: r.data, encoding: .utf8) ?? "")
        }
    }
}

/// Type-erasing Encodable wrapper (dictionaries of mixed values for request bodies).
struct AnyEncodable: Encodable {
    private let encodeFn: (Encoder) throws -> Void
    init(_ wrapped: Encodable) { encodeFn = wrapped.encode }
    func encode(to encoder: Encoder) throws { try encodeFn(encoder) }
}
