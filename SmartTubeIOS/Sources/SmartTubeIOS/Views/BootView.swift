import SwiftUI

/// Boot animation: picks up from the launch screen's sleeping Unc, wakes him with a
/// small bounce, then fades out over the app, which loads underneath the whole time.
struct BootView: View {
    // UI tests skip it so no run waits on the animation.
    @State private var isFinished = ProcessInfo.processInfo.arguments.contains("--uitesting")
    @State private var isAwake = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !isFinished {
            // Both images live in the app's asset catalog at 240 pt, the size and position
            // Launch Screen.storyboard uses, so the hand-off is invisible.
            Image("LaunchIcon")
                .overlay { Image("LaunchIconAwake").opacity(isAwake ? 1 : 0) }
                .scaleEffect(isAwake && !reduceMotion ? 1.1 : 1)
                .overlay(alignment: .bottom) {
                    Text(verbatim: "UncTube")
                        .font(.largeTitle.bold())
                        .fixedSize()
                        .alignmentGuide(.bottom) { $0[.top] }
                        .opacity(isAwake ? 1 : 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .transition(.opacity)
                .onAppear {
                    withAnimation(.bouncy(duration: 0.5, extraBounce: 0.15).delay(0.3)) {
                        isAwake = true
                    } completion: {
                        withAnimation(.easeInOut(duration: 0.4).delay(0.6)) { isFinished = true }
                    }
                }
        }
    }
}
