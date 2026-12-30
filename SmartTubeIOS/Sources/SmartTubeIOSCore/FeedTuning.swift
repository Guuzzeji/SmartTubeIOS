import Foundation

/// Featured-feed loop sizes and thresholds. The one place they are defined (AGENTS.md).
public enum FeedTuning {
    /// Most videos one channel may contribute per shaped page of Featured.
    public static let maxVideosPerChannelPerPage = 2
    /// Signed out, how many followed-channel uploads seed the first page.
    public static let featuredSeedCount = 15
    /// Related videos shown right after each seed on the first page; the rest are buffered.
    public static let relatedPerSeedOnFirstPage = 2
    /// Newest local-history entries that also seed the first page.
    public static let historySeeds = 3
    /// Videos appended per scroll page.
    public static let featuredPageSize = 20
    /// Random seeds whose related lists are fetched per buffer refill.
    public static let seedsPerRefill = 8
    /// Newest shown videos kept as seeds (sliding window).
    public static let seedPoolSize = 60
    /// Random videos of the feed being refreshed that seed the new first page.
    public static let refreshSeeds = 5
    /// Most related videos held back for later pages (sliding window).
    public static let relatedBufferMax = 120
    /// Paging starts when one of this many last videos appears on screen.
    public static let prefetchDistance = 10
    /// Seconds after which a feed refreshes itself when the app returns to the foreground.
    public static let staleAfter: TimeInterval = 15 * 60
    /// The same for signed-in Featured: YouTube's home repeats most videos on a quick refresh.
    public static let homeStaleAfter: TimeInterval = 3 * 60 * 60

    // MARK: Signed-in Featured (HomeFeed)

    /// Videos to choose the first page from; small, so it shows early.
    static let firstPagePool = 30
    /// Videos to choose later pages from: a page plus `orderLookahead`.
    static let pagePool = featuredPageSize + orderLookahead
    /// Shelves whose next page is fetched together.
    static let shelvesPerLoad = 4
    /// Stops a feed whose tokens never end. A whole home feed took about 60 requests.
    static let maxHomeRequests = 150

    // MARK: Order (FeedOrder)

    /// How many waiting videos compete for the next place.
    static let orderLookahead = 60
    /// A creator should not come back within this many videos.
    static let creatorGap = 6
    static let creatorPenalty = 100.0
    /// Similar titles among this many last videos push a video back.
    static let similarityWindow = 8
    static let similarityWeight = 30.0
    /// Titles at or below this similarity count as unrelated.
    static let unrelatedSimilarity = 0.66
    /// Titles above this similarity count as alike: at most `maxSimilarInWindow` in any
    /// `similarWindow` videos.
    static let similarThreshold = 0.71
    static let maxSimilarInWindow = 3
    static let similarWindow = 10
    static let similarLimitPenalty = 60.0
}
