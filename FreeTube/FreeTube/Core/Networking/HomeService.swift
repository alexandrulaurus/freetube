import Foundation
import OSLog
import YouTubeKit

protocol HomeServicing: Sendable {
    func fetchHome() async throws -> HomeFeed
    func fetchMore(continuation: String) async throws -> HomeFeed
    func fetchTrending() async throws -> [Video]
    func fetchMoreInSection(title: String, continuation: String) async throws -> HomeFeedSection
}

/// Wraps YouTubeKit's `HomeScreenResponse` (+Continuation) and `TrendingVideosResponse`.
final class HomeService: HomeServicing {
    private let preferences: UserPreferences
    private let client: YouTubeKitClient
    private let log = AppLog(subsystem: "com.leshko.freetube", category: "HomeService")
    
    private var videos: [Video]
    
    nonisolated init(client: YouTubeKitClient = .shared, preferences: UserPreferences = .shared) {
        self.client = client
        self.videos = []
        self.preferences = preferences
    }

    func fetchHome() async throws -> HomeFeed {
        log.info("Fetching home feed")
        do {
            let response = try await HomeScreenResponse.sendThrowingRequest(
                youtubeModel: client.model,
                data: [:]
            )
            let newVideos = response.results
                .filter {
                    let isShort = preferences.hideShorts && ($0.isShort ?? false)
                    return !isShort
                }
                .map(Mappers.video(from:))
//            var seenIds = Set(videos.map(\.id))
//            videos = newVideos.filter { seenIds.insert($0.id).inserted }
            var sections: [HomeFeedSection] = []
            if !newVideos.isEmpty {
                sections.append(HomeFeedSection(id: "home-All", title: "All", videos: newVideos, continuation: response.continuationToken))
            }
            // Continuations require visitor data and that might not be available yet,
            // use it from the HomeScreenResponse
            if let visitorData = response.visitorData, !visitorData.isEmpty {
                client.model.visitorData = visitorData
                client.tvHtmlModel.visitorData = visitorData
            }
            // first chip is All but it's contents were already fetched, skip it
            for chip in response.chipNavigationInfo.dropFirst(1) {
                if let continuation = chip.continuation {
//                    let chipResponse = try await HomeScreenResponse.Continuation.sendThrowingRequest(
//                        youtubeModel: client.model,
//                        data: [.continuation: continuation]
//                    )
//                    if !chipResponse.results.isEmpty {
                        sections.append(HomeFeedSection(
                            id: "home-\(chip.name)",
                            title: chip.name,
                            videos: [],
                            continuation: chip.continuation
                        ))
//                    }
                }
            }
            if !sections.isEmpty {
                return HomeFeed(sections: sections, continuationToken: response.continuationToken)
            }
            // YouTube returns an empty home feed for anonymous users (no cookies). We don't want
            // the user staring at a blank tab in that case, so fall back to a curated discovery
            // grid: one section per evergreen category, populated via SearchResponse.
            log.notice("HomeScreenResponse empty — falling back to discovery categories")
            return try await fetchDiscoveryFeed()
        } catch {
            log.error("HomeScreenResponse failed: \(String(describing: error), privacy: .public)")
            // Network failure → still try the discovery fallback so the tab isn't useless.
            if let fallback = try? await fetchDiscoveryFeed() {
                return fallback
            }
            throw YouTubeServiceError.network(error)
        }
    }

    /// Issues a few parallel `SearchResponse` requests for evergreen categories and turns the
    /// results into one section per category. Used when the personalized home feed isn't available
    /// (i.e. anonymous YouTubeKit session).
    private func fetchDiscoveryFeed() async throws -> HomeFeed {
        let categories = ["Trending", "Music", "Gaming", "News", "Sports"]
        let sections = await withTaskGroup(of: HomeFeedSection?.self) { group -> [HomeFeedSection] in
            for category in categories {
                group.addTask { [client] in
                    do {
                        let response = try await SearchResponse.sendThrowingRequest(
                            youtubeModel: client.model,
                            data: [.query: category]
                        )
                        let videos = response.results
                            .prefix(20)
                            .compactMap { $0 as? YTVideo }
                            .map(Mappers.video(from:))
                        guard !videos.isEmpty else { return nil }
                        return HomeFeedSection(id: "discovery-\(category)", title: category, videos: videos)
                    } catch {
                        return nil
                    }
                }
            }
            var out: [HomeFeedSection] = []
            for await section in group { if let section { out.append(section) } }
            // Preserve the configured category order so the UI is deterministic across launches.
            let order = Dictionary(uniqueKeysWithValues: categories.enumerated().map { ($1, $0) })
            return out.sorted { (order[$0.title ?? ""] ?? .max) < (order[$1.title ?? ""] ?? .max) }
        }
        return HomeFeed(sections: sections, continuationToken: nil)
    }

    func fetchMore(continuation: String) async throws -> HomeFeed {
        log.info("Fetching home continuation")
        do {
            let response = try await HomeScreenResponse.Continuation.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.continuation: continuation]
            )
            let newVideos = response.results
                .filter {
                    let isShort = preferences.hideShorts && ($0.isShort ?? false)
                    return !isShort
                }
                .map(Mappers.video(from:))
            var seenIds = Set(videos.map(\.id))
            videos = newVideos.filter { seenIds.insert($0.id).inserted }
            let section = HomeFeedSection(id: "home-cont-\(UUID().uuidString)", title: nil, videos: videos, continuation: response.continuationToken)
            return HomeFeed(sections: [section], continuationToken: response.continuationToken)
        } catch {
            throw YouTubeServiceError.network(error)
        }
    }
    
    func fetchMoreInSection(title: String, continuation: String) async throws -> HomeFeedSection {
        log.info("fetchMoreInSection title=\(title)")
        do {
            let response = try await HomeScreenResponse.Continuation.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.continuation: continuation]
            )
            let newVideos = response.results
                .filter {
                    let isShort = preferences.hideShorts && ($0.isShort ?? false)
                    return !isShort
                }
                .map(Mappers.video(from:))
//            var seenIds = Set(videos.map(\.id))
//            videos = newVideos.filter { seenIds.insert($0.id).inserted }
            return HomeFeedSection(id: "home-\(title)", title: title, videos: newVideos, continuation: response.continuationToken)
        } catch {
            throw YouTubeServiceError.network(error)
        }
    }

    func fetchTrending() async throws -> [Video] {
        log.info("Fetching trending")
        // TODO: TrendingVideosResponse — YouTubeKit doesn't ship a dedicated trending response; the
        // home feed already covers the common case. Returning the home results here is acceptable.
        return try await fetchHome().sections.flatMap(\.videos)
    }
}
