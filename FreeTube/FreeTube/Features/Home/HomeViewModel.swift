import Foundation
import Observation
import OSLog

@available(iOS 17.0, *)
@Observable
@MainActor
final class HomeViewModel {
    private(set) var sections: [HomeFeedSection] = []
    private(set) var isLoading: Bool = false
    private(set) var continuationToken: String?
    var errorState: ErrorState?

    private let metadataPrefetcher: VideoMetadataPrefetcher
    private let service: any HomeServicing
    private let log = AppLog(subsystem: "com.leshko.freetube", category: "HomeViewModel")

    init(
        service: any HomeServicing = HomeService(),
        metadataPrefetcher: VideoMetadataPrefetcher = .shared
    ) {
        self.service = service
        self.metadataPrefetcher = metadataPrefetcher
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let feed = try await service.fetchHome()
            sections = feed.sections
            continuationToken = feed.continuationToken
        } catch {
            log.error("Home fetch failed: \(String(describing: error), privacy: .public)")
            errorState = ErrorState(from: error)
        }
    }

    func loadMore() async {
        guard let token = continuationToken, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let feed = try await service.fetchMore(continuation: token)
            sections.append(contentsOf: feed.sections)
            continuationToken = feed.continuationToken
        } catch {
            errorState = ErrorState(from: error)
        }
    }
    
    func loadSection(id: String) async {
        guard let index = sections.firstIndex(where: { $0.id == id }),
              let title = sections[index].title,
              let continuation = sections[index].continuation,
              !sections[index].isLoadingMore else { return }
        sections[index].isLoadingMore = true
        defer { if let index = sections.firstIndex(where: { $0.id == id }) { sections[index].isLoadingMore = false } }
        do {
            let result = try await service.fetchMoreInSection(
                title: title,
                continuation: continuation
            )
            guard let index = sections.firstIndex(where: { $0.id == id }) else { return }
            sections[index].videos.append(contentsOf: result.videos)
            sections[index].continuation = result.continuation

        } catch {
            errorState = ErrorState(from: error)
        }
    }
    
    func removeVideo(id: String) {
        for index in sections.indices {
            sections[index].videos.removeAll {
                $0.id == id
            }
        }
    }

    func refresh() async {
        continuationToken = nil
        sections = []
        await load()
    }
    
    func prefetchMetadata(for video: Video) {
        Task { await metadataPrefetcher.enqueue(videoID: video.id) }
    }
}
