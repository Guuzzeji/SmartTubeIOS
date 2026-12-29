import SwiftUI

extension View {
    /// The app's standard sheet: no Done button, a grabber shows that it swipes down to close.
    func swipeToCloseSheet(detents: Set<PresentationDetent> = [.medium, .large]) -> some View {
        presentationDetents(detents)
            .presentationDragIndicator(.visible)
            // Opaque: at the medium detent the glass sheet let the page bleed through the text.
            .presentationBackground(Color(.systemBackground))
    }
}
