import SmartTubeIOSCore
import SwiftUI

// Sheets shared by the watch page and the TOS fallback player.

// MARK: - ChaptersSheet

/// Every chapter; the current one is marked. Picking one seeks there.
struct ChaptersSheet: View {
    let chapters: [Chapter]
    let current: Chapter?
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        NavigationStack {
            List(chapters) { chapter in
                Button {
                    onSeek(chapter.startTime)
                } label: {
                    HStack(spacing: 12) {
                        Text(formatDuration(chapter.startTime))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(chapter.id == current?.id ? Color.red : .secondary)
                            .frame(minWidth: 44, alignment: .leading)
                        Text(chapter.title)
                            .font(.subheadline.weight(chapter.id == current?.id ? .semibold : .regular))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
        }
        .swipeToCloseSheet()
    }
}

// MARK: - DescriptionSheet

/// Full title, stats, linked description and chapter list.
struct DescriptionSheet: View {
    let video: Video
    let chapters: [Chapter]
    let onSeek: (TimeInterval) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(video.title)
                        .font(.title3.weight(.semibold))
                    let stats = [video.formattedViewCount, video.ageText() ?? ""].filter { !$0.isEmpty }
                    if !stats.isEmpty {
                        Text(stats.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let text = video.description, !text.isEmpty {
                        Text(descriptionAttributedString(text))
                            .font(.subheadline)
                            .textSelection(.enabled)
                    }
                    if !chapters.isEmpty {
                        Text("Chapters")
                            .font(.headline.weight(.semibold))
                        ForEach(chapters) { chapter in
                            Button {
                                onSeek(chapter.startTime)
                            } label: {
                                HStack(spacing: 12) {
                                    Text(formatDuration(chapter.startTime))
                                        .font(.subheadline.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(chapter.title)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Description")
            .navigationBarTitleDisplayMode(.inline)
            // smarttube://seek/<seconds> links from timestamps seek the player.
            .environment(
                \.openURL,
                OpenURLAction { url in
                    if url.scheme == "smarttube", url.host == "seek",
                        let seconds = TimeInterval(url.lastPathComponent)
                    {
                        onSeek(seconds)
                        return .handled
                    }
                    return .systemAction
                })
        }
        .swipeToCloseSheet()
    }
}

// MARK: - CommentsSheet

struct CommentsSheet: View {
    let controller: CommentsController

    var body: some View {
        NavigationStack {
            CommentsListView(controller: controller)
                .navigationTitle("Comments")
                .navigationBarTitleDisplayMode(.inline)
        }
        .swipeToCloseSheet()
        .accessibilityIdentifier(AccessibilityID.Watch.commentsSheet)
    }
}

// MARK: - Description links

/// Links URLs and turns MM:SS / HH:MM:SS spans into smarttube://seek/<seconds> links.
func descriptionAttributedString(_ string: String) -> AttributedString {
    var attributed = AttributedString(string)
    if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
        let matches = detector.matches(in: string, range: NSRange(location: 0, length: (string as NSString).length))
        for match in matches {
            guard let range = Range(match.range, in: string), let url = match.url,
                let attrRange = Range(range, in: attributed)
            else { continue }
            attributed[attrRange].link = url
        }
    }
    // URLs take precedence over timestamps.
    for (range, seconds) in findTimestamps(in: string) {
        guard let attrRange = Range(range, in: attributed), attributed[attrRange].link == nil else { continue }
        attributed[attrRange].link = URL(string: "smarttube://seek/\(Int(seconds))")
    }
    return attributed
}
