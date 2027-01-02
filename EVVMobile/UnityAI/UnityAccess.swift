import Foundation
import AuthenticationServices
#if canImport(UIKit)
import UIKit
#endif

// Unity AI build 140 (2027-01-02) — "Give access".
//
// When Unity lacks a Google permission it needs (today: Calendar, for meeting
// slots) the briefing says "Please give me access to your Google Calendar so I
// can find times that work." with a "Give access" button; More → Unity has the
// same action. Flow (server evv-poc v0.4.907):
//   1. POST /ai/me/google-connect-token → {token, url}   (url = /auth/google?calendar=1&ct=…)
//   2. ASWebAuthenticationSession(url, callbackURLScheme: GoogleAuthConfig.reversedClientID),
//      prefersEphemeralWebBrowserSession = false (reuse the Safari Google session)
//   3. server stores the grant for the ct user and redirects to
//      <reversedClientID>:/google-connected?ok=1   (or ?ok=0&error=…)
//   4. ok=1 → GET /ai/me/briefing?force=1 so the slot buttons show up now.
// User-facing copy never says "connect".

/// Opens a URL in a system web-auth sheet and returns the callback URL.
protocol UnityWebAuthenticating {
    @MainActor func authenticate(url: URL, callbackScheme: String) async throws -> URL
}

enum UnityAccessError: LocalizedError {
    case cancelled
    case badLink
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .cancelled: return nil
        case .badLink: return "Couldn't open the Google access page. Try again in a moment."
        case .failed(let m): return m
        }
    }
}

/// Result of the callback: ok=1 / ok=0&error=…
struct UnityAccessCallback: Equatable {
    let ok: Bool
    let error: String?

    init(ok: Bool, error: String?) { self.ok = ok; self.error = error }

    init?(url: URL) {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let q = comps.queryItems ?? []
        let okValue = q.first(where: { $0.name == "ok" })?.value
        ok = okValue == "1" || okValue == "true"
        error = q.first(where: { $0.name == "error" })?.value
    }

    /// Plain words for ok=0 (shown inline under the briefing / in More).
    var message: String {
        switch error ?? "" {
        case "account_mismatch":
            return "That Google account doesn't match the one you signed in with. Tap Give access and choose your fbhi.net account."
        case "access_denied":
            return "Google access wasn't given. Tap Give access when you're ready."
        case "expired", "bad_token", "invalid_token":
            return "That access link expired. Tap Give access to try again."
        default:
            return "Google didn't give access. Tap Give access to try again."
        }
    }
}

final class UnityWebAuthenticator: NSObject, UnityWebAuthenticating, ASWebAuthenticationPresentationContextProviding {
    private var active: ASWebAuthenticationSession?

    @MainActor
    func authenticate(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { [weak self] cb, error in
                self?.active = nil
                if let error = error {
                    let ns = error as NSError
                    if ns.domain == ASWebAuthenticationSessionErrorDomain,
                       ns.code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        cont.resume(throwing: UnityAccessError.cancelled)
                    } else {
                        cont.resume(throwing: UnityAccessError.failed("Couldn't finish giving access: \(error.localizedDescription)"))
                    }
                    return
                }
                guard let cb = cb else { cont.resume(throwing: UnityAccessError.badLink); return }
                cont.resume(returning: cb)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.active = session
            if !session.start() {
                self.active = nil
                cont.resume(throwing: UnityAccessError.badLink)
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        return windows.first(where: { $0.isKeyWindow }) ?? windows.first ?? ASPresentationAnchor()
    }
}
