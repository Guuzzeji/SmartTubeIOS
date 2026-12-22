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

    var body: some View {
        AsyncImage(url: url) { phase in
            if case .success(let image) = phase {
                image.resizable().scaledToFill()
            } else {
                Circle().fill(Color(.tertiarySystemFill))
                    .overlay(Image(systemName: AppSymbol.person).foregroundStyle(.secondary))
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
