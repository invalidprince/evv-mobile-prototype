import SwiftUI

struct LoginView: View {
    @EnvironmentObject var appState: AppState
    @State private var isGoogleLoggingIn = false
    @State private var googleLoginError = ""
    @State private var showGoogleError = false

    // Account login state
    @State private var email = ""
    @State private var password = ""
    @State private var isAccountLoggingIn = false
    @State private var accountLoginError = ""
    @State private var showAccountError = false

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 12) {
                // Unity brand mark (2026-12-29 rebrand) — the full-bleed app-icon
                // artwork, rounded like a home-screen tile.
                Image("UnityMark")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Theme.brandLavender.opacity(0.25), lineWidth: 1)
                    )
                    .shadow(color: Theme.brandViolet.opacity(0.35), radius: 18, x: 0, y: 6)
                    .accessibilityHidden(true)
                Text(AppEnvironment.brandName)
                    .font(.largeTitle.bold())
                    .foregroundColor(.white)
                #if UNITY_AI
                Text("Your Unity assistant — full thinking power, signed in as you")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundColor(Theme.brandLavender)
                    .padding(.horizontal, 24)
                #else
                Text("Care Coordination Platform")
                    .font(.subheadline)
                    .foregroundColor(Theme.brandLavender)
                #endif
                if AppEnvironment.isStaging {
                    // Staging build: same code, different bundle + backend. Make it
                    // impossible to confuse with the live app at a glance.
                    Text("STAGING · \(AppEnvironment.apiHost)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.orange)
                        .clipShape(Capsule())
                        .accessibilityIdentifier("login.stagingBadge")
                }
            }

            Spacer()

            VStack(spacing: 16) {
                // Unity AI (2027-01-01): Google SSO only — same sign-in as the
                // dashboard, no email/password form, no second auth system.
                #if !UNITY_AI
                // MARK: - Account Login (email + password)
                VStack(spacing: 12) {
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .padding()
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(10)

                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .padding()
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(10)

                    Button(action: doAccountLogin) {
                        HStack {
                            if isAccountLoggingIn {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Image(systemName: "person.crop.circle.fill")
                                Text("Log In")
                                    .font(.headline)
                            }
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 52)
                        .background(Theme.brandGradient)
                        .cornerRadius(12)
                    }
                    .disabled(isAccountLoggingIn || email.isEmpty || password.isEmpty)
                    .alert("Login Error", isPresented: $showAccountError) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text(accountLoginError)
                    }
                }

                // Divider
                HStack {
                    Rectangle().fill(Color(.systemGray4)).frame(height: 1)
                    Text("or").font(.caption).foregroundColor(.secondary)
                    Rectangle().fill(Color(.systemGray4)).frame(height: 1)
                }
                #endif

                // MARK: - Google Sign-In
                Button(action: doGoogleLogin) {
                    HStack(spacing: 12) {
                        Text("G")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundColor(Color(red: 0.26, green: 0.52, blue: 0.96))
                            .frame(width: 32, height: 32)
                            .background(Color.white)
                            .clipShape(Circle())
                        if isGoogleLoggingIn {
                            ProgressView()
                                .tint(.primary)
                        } else {
                            Text("Sign in with Google")
                                .font(.headline)
                                .foregroundColor(.white)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                    .background(Color.white.opacity(0.14))
                    .cornerRadius(12)
                }
                .disabled(isGoogleLoggingIn)
                .alert("Sign-In Error", isPresented: $showGoogleError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(googleLoginError)
                }

                Text("Use your @fbhi.net Google account")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 32)

            Spacer()

            Text(AppEnvironment.versionLabel)
                .font(.caption2)
                .foregroundColor(.secondary)
                .padding(.bottom, 8)
        }
        // Unity rebrand: login always renders on the brand navy, so force the dark
        // variants of the system colors (fields, secondary text, dividers) for
        // contrast regardless of the device appearance setting.
        .environment(\.colorScheme, .dark)
        .background(Theme.brandNavy.ignoresSafeArea())
        // Build 75: email + password. No scroll container here, so drag is a
        // no-op by construction — Done bar and tap-outside are what matter,
        // and the modifier is applied whole so login can't drift from the
        // rest of the app later.
        .keyboardDismissable()
        #if DEBUG && targetEnvironment(simulator)
        // Build 142 — UI-test sign-in hook (DEBUG + simulator ONLY, never in a
        // TestFlight binary). XCUITests that must exercise the REAL server
        // (lost-chat regression, briefing-once) pass a test account through
        // the launch environment; nothing is ever stored in the repo or the
        // app. Absent env ⇒ no behaviour change.
        .task {
            let env = ProcessInfo.processInfo.environment
            guard let email = env["UNITYAI_TEST_EMAIL"], let pw = env["UNITYAI_TEST_PASSWORD"],
                  !email.isEmpty, !pw.isEmpty, !appState.isLoggedIn else { return }
            do { try await appState.loginWithServer(email: email, password: pw) }
            catch { await MainActor.run { googleLoginError = "Test sign-in failed: \(error.localizedDescription)"; showGoogleError = true } }
        }
        #endif
    }

    // MARK: - Account Login

    private func doAccountLogin() {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else { return }

        // Build 112 — App Review demo credentials open the offline demo
        // (sample data, no network, nothing syncs). See Config/*.xcconfig.
        if AppEnvironment.isReviewDemoLogin(email: trimmedEmail, password: password) {
            password = ""
            appState.loginAsDemo()
            return
        }

        isAccountLoggingIn = true

        Task {
            do {
                try await appState.loginWithServer(email: trimmedEmail, password: password)
            } catch let error as APIError {
                await MainActor.run {
                    accountLoginError = error.errorDescription ?? "Login failed"
                    showAccountError = true
                }
            } catch {
                await MainActor.run {
                    accountLoginError = error.localizedDescription
                    showAccountError = true
                }
            }
            await MainActor.run {
                isAccountLoggingIn = false
            }
        }
    }

    // MARK: - Google Login

    private func doGoogleLogin() {
        guard GoogleAuthConfig.isConfigured else {
            googleLoginError = "Google Sign-In isn't configured yet. Contact your administrator."
            showGoogleError = true
            return
        }
        isGoogleLoggingIn = true

        Task {
            do {
                let idToken = try await GoogleAuthService.shared.authenticate()
                try await appState.loginWithGoogle(idToken: idToken)
            } catch let error as GoogleAuthError {
                await MainActor.run {
                    if let desc = error.errorDescription {
                        googleLoginError = desc
                        showGoogleError = true
                    }
                    // userCancelled has nil description → silent no-op
                }
            } catch let error as APIError {
                await MainActor.run {
                    googleLoginError = error.errorDescription ?? "Login failed"
                    showGoogleError = true
                }
            } catch {
                await MainActor.run {
                    googleLoginError = error.localizedDescription
                    showGoogleError = true
                }
            }
            await MainActor.run {
                isGoogleLoggingIn = false
            }
        }
    }
}
