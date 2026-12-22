import SwiftUI

// MARK: - SignInView
//
// Google Device Authorization Grant sign-in, phone first, in three steps: copy the
// code, open the activation page and sign in with Google, come back. The app polls
// in the background and closes this sheet when the account is linked.

public struct SignInView: View {
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showError = false
    @State private var didCopy = false

    public init() {}

    public var body: some View {
        NavigationStack {
            Group {
                if let info = auth.pendingActivation {
                    activationView(info: info)
                } else {
                    loadingView
                }
            }
            // The page has its own large title; the bar only holds Cancel.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        auth.cancelSignIn()
                        dismiss()
                    }
                }
            }
            .alert("Can't sign in", isPresented: $showError, presenting: auth.error) { _ in
                Button("Try again") { Task { await auth.beginSignIn() } }
                Button("Cancel", role: .cancel) { auth.error = nil }
            } message: { err in
                Text(err.localizedDescription)
            }
            .onChange(of: auth.error == nil ? 0 : 1) { _, hasError in
                if hasError == 1 { showError = true }
            }
        }
        .task {
            await auth.beginSignIn()
        }
        .onChange(of: auth.isSignedIn) { _, signedIn in
            if signedIn { dismiss() }
        }
        // Adding another account keeps isSignedIn true; the new account becoming active ends the flow.
        .onChange(of: auth.activeAccountID) { _, id in
            if id != nil { dismiss() }
        }
    }

    // MARK: - Loading screen

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView()
                .controlSize(.large)
            Text("Getting your sign-in code")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Activation code screen

    private func activationView(info: AuthService.ActivationInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Sign in with Google")
                        .font(.largeTitle.bold())
                    Text("Sync your subscriptions, playlists and Watch later. It takes three steps.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }

                step(1, "Copy your code") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(info.userCode)
                            .font(.system(size: 30, weight: .semibold, design: .monospaced))
                            .tracking(2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                Color(.secondarySystemBackground),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .textSelection(.enabled)
                            .accessibilityLabel("Code \(info.userCode.map(String.init).joined(separator: " "))")
                            .accessibilityIdentifier("signIn.code")
                        Button {
                            UIPasteboard.general.string = info.userCode
                            withAnimation(AppMotion.standard) { didCopy = true }
                        } label: {
                            Label(
                                didCopy ? "Copied" : "Copy code",
                                systemImage: didCopy ? AppSymbol.checkmark : AppSymbol.copyDoc
                            )
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                        .tint(.primary)
                        .accessibilityIdentifier("signIn.copyButton")
                    }
                }

                step(2, "Open the page and sign in with Google") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Paste the code if it isn't filled in, then choose your Google account and allow access.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button {
                            UIPasteboard.general.string = info.userCode
                            didCopy = true
                            openURL(activationURL(info: info))
                        } label: {
                            Label("Open sign-in page", systemImage: AppSymbol.openExternal)
                                .font(.body.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                        .tint(.primary)
                        .foregroundStyle(Color(.systemBackground))
                        .accessibilityIdentifier("signIn.openPageButton")
                    }
                }

                step(3, "Come back here") {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("This closes by itself once you're signed in. Then go watch some videos.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    CountdownView(expiresAt: info.expiresAt) {
                        // Code expired — restart
                        Task { await auth.beginSignIn() }
                    }
                    Button("Get a new code") {
                        didCopy = false
                        Task { await auth.beginSignIn() }
                    }
                    .font(.footnote)
                    .tint(.secondary)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    /// Activation page with the code pre-filled (Google's device page accepts user_code).
    private func activationURL(info: AuthService.ActivationInfo) -> URL {
        guard var components = URLComponents(url: info.verificationURL, resolvingAgainstBaseURL: false) else {
            return info.verificationURL
        }
        components.queryItems = (components.queryItems ?? []) + [URLQueryItem(name: "user_code", value: info.userCode)]
        return components.url ?? info.verificationURL
    }

    /// A numbered step: a filled number badge, the title, then its content.
    private func step(_ number: Int, _ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text("\(number)")
                .font(.headline.monospacedDigit())
                .foregroundStyle(Color(.systemBackground))
                .frame(width: 32, height: 32)
                .background(Color.primary, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.headline)
                    .padding(.top, 5)
                    .accessibilityLabel("Step \(number): \(title)")
                content()
            }
        }
    }
}

// MARK: - CountdownView

private struct CountdownView: View {
    let expiresAt: Date
    let onExpired: () -> Void

    @State private var remaining: TimeInterval = 0

    var body: some View {
        Group {
            if remaining > 0 {
                Label(timeString, systemImage: AppSymbol.clock)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            } else {
                Text("Code expired")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            remaining = max(0, expiresAt.timeIntervalSinceNow)
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                remaining = max(0, expiresAt.timeIntervalSinceNow)
            }
            // Give an in-flight poll (e.g. fired by handleForeground on app return)
            // a few seconds to complete before creating a new device code.
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            onExpired()
        }
    }

    private var timeString: String {
        let mins = Int(remaining) / 60
        let secs = Int(remaining) % 60
        let fmt = String(localized: "Code expires in %d:%02d", bundle: .module)
        return String(format: fmt, mins, secs)
    }
}
