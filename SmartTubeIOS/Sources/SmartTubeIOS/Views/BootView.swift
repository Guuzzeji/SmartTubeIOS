import SwiftUI

/// Boot animation: picks up from the launch screen's switched-off TV, lights the panel,
/// then fades out over the app, which loads underneath the whole time.
struct BootView: View {
    // UI tests skip it so no run waits on the animation.
    @State private var isFinished = ProcessInfo.processInfo.arguments.contains("--uitesting")
    @State private var isLit = false

    var body: some View {
        if !isFinished {
            // Both images live in the app's asset catalog at 240 pt, the size and position
            // Launch Screen.storyboard uses, so the hand-off is invisible.
            Image("LaunchIcon")
                .overlay { Image("LaunchIconLit").opacity(isLit ? 1 : 0) }
                .overlay(alignment: .bottom) {
                    Text(verbatim: "UncTube")
                        .font(.largeTitle.bold())
                        .fixedSize()
                        .alignmentGuide(.bottom) { $0[.top] }
                        .opacity(isLit ? 1 : 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .transition(.opacity)
                .onAppear {
                    withAnimation(.easeOut(duration: 0.5).delay(0.25)) {
                        isLit = true
                    } completion: {
                        withAnimation(.easeInOut(duration: 0.4).delay(0.6)) { isFinished = true }
                    }
                }
        }
    }
}
