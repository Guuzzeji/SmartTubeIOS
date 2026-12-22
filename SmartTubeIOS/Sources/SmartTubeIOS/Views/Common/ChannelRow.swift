import SmartTubeIOSCore
import SwiftUI

// MARK: - ChannelRow

/// One channel of the active account; tapping it makes it the active channel.
struct ChannelRow: View {
    @Environment(AuthService.self) private var auth
    let channel: YouTubeChannel

    var body: some View {
        Button {
            auth.selectChannel(channel)
        } label: {
            HStack(spacing: 12) {
                AvatarImage(url: channel.avatarURL)
                VStack(alignment: .leading, spacing: 4) {
                    Text(channel.name)
                        .foregroundStyle(.primary)
                    if channel.isPrimary {
                        Text("Primary account")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if channel.pageId == auth.activePageId {
                    Image(systemName: AppSymbol.checkmark)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(channel.pageId == auth.activePageId ? .isSelected : [])
    }
}

// MARK: - AvatarImage

/// Round 40 pt avatar with a person placeholder.
struct AvatarImage: View {
    let url: URL?
    /// Shown as a monogram while the image loads or when there is no URL.
    var name: String? = nil
    var size: CGFloat = 40

    var body: some View {
        AsyncImage(url: url) { phase in
            if case .success(let image) = phase {
                image.resizable().scaledToFill()
            } else {
                Circle().fill(Color(.tertiarySystemFill))
                    .overlay {
                        if let initial = name?.first {
                            Text(String(initial).uppercased())
                                .font(.system(size: size * 0.42, weight: .medium))
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: AppSymbol.person).foregroundStyle(.secondary)
                        }
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
