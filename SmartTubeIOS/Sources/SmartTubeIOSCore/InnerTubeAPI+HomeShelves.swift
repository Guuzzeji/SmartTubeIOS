import Foundation
import os

private let tubeLog = Logger(subsystem: appSubsystem, category: "InnerTube")

/// One page of the signed-in TV home feed. Each shelf's `nextPageToken` loads more of that
/// shelf; the page's own token loads more shelves. The two must not be mixed up.
public struct HomeShelves: Sendable {
    public var shelves: [VideoGroup]
    public var nextPageToken: String?

    public init(shelves: [VideoGroup] = [], nextPageToken: String? = nil) {
        self.shelves = shelves
        self.nextPageToken = nextPageToken
    }
}

extension InnerTubeAPI {
    /// Fetches a page of the signed-in home feed as shelves. More of one shelf comes from
    /// `fetchHome(continuationToken:)` with the shelf's token.
    public func fetchHomeShelves(continuationToken: String? = nil) async throws -> HomeShelves {
        let data = try await postHomeBrowse(continuationToken: continuationToken)
        updateVisitorData(from: data)
        let page = parseHomeShelves(from: data)
        tubeLog.notice(
            "fetchHomeShelves → \(page.shelves.count, privacy: .public) shelves, more=\(page.nextPageToken != nil, privacy: .public)"
        )
        return page
    }

    /// First page: tvBrowseRenderer → tvSurfaceContentRenderer → sectionListRenderer.
    /// Later pages: continuationContents → sectionListContinuation. Shelves without videos
    /// are dropped. An unknown shape falls back to one untitled shelf from the flat parser.
    func parseHomeShelves(from json: [String: Any]) -> HomeShelves {
        func child(_ dict: [String: Any]?, _ key: String) -> [String: Any]? { dict?[key] as? [String: Any] }

        let surface = child(
            child(child(child(json, "contents"), "tvBrowseRenderer"), "content"), "tvSurfaceContentRenderer")
        let list =
            child(child(json, "continuationContents"), "sectionListContinuation")
            ?? child(child(surface, "content"), "sectionListRenderer")
        guard let list else {
            guard let flat = try? parseVideoGroup(from: json, title: nil), !flat.videos.isEmpty else {
                return HomeShelves()
            }
            return HomeShelves(shelves: [flat])
        }
        let sections = list["contents"] as? [[String: Any]] ?? []
        let shelves = sections.compactMap { section -> VideoGroup? in
            guard let shelf = child(section, "shelfRenderer"),
                let group = try? parseVideoGroup(from: section, title: shelfTitle(shelf)), !group.videos.isEmpty
            else { return nil }
            return group
        }
        let token = (list["continuations"] as? [[String: Any]])?.first
            .flatMap { child($0, "nextContinuationData")?["continuation"] as? String }
        return HomeShelves(shelves: shelves, nextPageToken: token)
    }

    private func shelfTitle(_ shelf: [String: Any]) -> String? {
        let header = (shelf["headerRenderer"] as? [String: Any])?["shelfHeaderRenderer"] as? [String: Any]
        let lockup = (header?["avatarLockup"] as? [String: Any])?["avatarLockupRenderer"] as? [String: Any]
        return (lockup?["title"] as? [String: Any]).flatMap { extractText($0) }
    }
}
