import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - SignInView
//
// Google Device Authorization Grant sign-in UI (mirrors Android's equivalent).
// No browser redirect — the user enters a short code at youtube.com/activate.

public struct SignInView: View {
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showError = false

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
            .navigationTitle("Sign in")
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
            Text("Connecting to Google…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Activation code screen

    /// Builds the URL that Google accepts to auto-fill the user code:
    /// https://www.google.com/device?user_code=XXXX-XXXX
    private func activationQRURL(info: AuthService.ActivationInfo) -> String {
        guard var components = URLComponents(url: info.verificationURL, resolvingAgainstBaseURL: false) else {
            return info.verificationURL.absoluteString
        }
        let existing = components.queryItems ?? []
        components.queryItems = existing + [URLQueryItem(name: "user_code", value: info.userCode)]
        return components.url?.absoluteString ?? info.verificationURL.absoluteString
    }

    private func activationView(info: AuthService.ActivationInfo) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 20)

                Image(systemName: AppSymbol.tvMediabox)
                    .font(.system(size: 64))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text("Activate SmartTube")
                        .font(.title2.weight(.semibold))
                    Text(
                        "On this device, tap the button below — the sign-in page opens with your code already filled in."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }

                // Primary CTA: opens the activation URL with user_code pre-filled.
                Button {
                    openURL(URL(string: activationQRURL(info: info)) ?? info.verificationURL)
                } label: {
                    Label("Open activation page", systemImage: AppSymbol.openExternal)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                // ── Or: scan from another device ────────────────────────────
                HStack(spacing: 8) {
                    Rectangle().fill(Color(.separator)).frame(height: 1)
                    Text("Or scan from another device")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Rectangle().fill(Color(.separator)).frame(height: 1)
                }

                // QR code — scan to open the activation URL with code pre-filled
                QRCodeView(content: activationQRURL(info: info))
                    .frame(width: 180, height: 180)
                    .padding(8)
                    .background(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("QR code for the activation page")

                Text("Scan to open activation page")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                // User code box
                Text(info.userCode)
                    .font(.system(size: 42, weight: .semibold, design: .monospaced))
                    .tracking(6)
                    .padding(.vertical, 20)
                    .padding(.horizontal, 32)
                    .background(Color(.tertiarySystemFill))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                Button {
                    UIPasteboard.general.string = info.userCode
                } label: {
                    Label("Copy code", systemImage: AppSymbol.copyDoc)
                }
                .buttonStyle(.bordered)

                // Countdown
                CountdownView(expiresAt: info.expiresAt) {
                    // Code expired — restart
                    Task { await auth.beginSignIn() }
                }

                VStack(spacing: 8) {
                    ProgressView()
                    Text("Waiting for authorization…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)

                Button(role: .cancel) {
                    auth.cancelSignIn()
                } label: {
                    Text("Use a different account")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 20)
            }
            .padding()
        }
    }
}

// MARK: - QRCodeView

struct QRCodeView: View {
    let content: String

    var body: some View {
        if let img = makeQRImage() {
            GeometryReader { geo in
                img
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        } else {
            Image(systemName: AppSymbol.qrcode)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
        }
    }

    private func makeQRImage() -> Image? {
        let filter = CIFilter.qrCodeGenerator()
        filter.correctionLevel = "M"
        guard let data = content.data(using: .utf8) else { return nil }
        filter.message = data

        guard let ciImage = filter.outputImage else { return nil }

        // Scale up so the QR is crisp at any display size
        let scale = CGAffineTransform(scaleX: 10, y: 10)
        let scaled = ciImage.transformed(by: scale)

        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }

        let uiImage = UIImage(cgImage: cgImage)
        return Image(uiImage: uiImage)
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
