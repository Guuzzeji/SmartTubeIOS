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
}
