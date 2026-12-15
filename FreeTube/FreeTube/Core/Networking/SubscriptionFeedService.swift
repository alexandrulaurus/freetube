//
//  SubscriptionFeedService.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 15/12/2026.
//
import Foundation
import OSLog
import YouTubeKit

protocol SubscriptionFeedLoading: Sendable {
    func fetchFeed() async throws -> SubscriptionFeed
    func fetchMore(continuation: String) async throws -> SubscriptionFeed
}

/// Wraps YouTubeKit's `AccountSubscriptionsFeedResponse` and `TVAccountSubscriptionsFeedResponse` (+Continuation)
final class SubscriptionFeedService: SubscriptionFeedLoading {
    private let client: YouTubeKitClient
    private let log = AppLog(subsystem: "com.leshko.freetube", category: "SubscriptionFeedService")

    nonisolated init(client: YouTubeKitClient = .shared) {
        self.client = client
    }

    func fetchFeed() async throws -> SubscriptionFeed {
        log.debug("Fetching subscription feed")
        do {
            let response = try await TVAccountSubscriptionsFeedResponse.sendThrowingRequest(
                youtubeModel: client.tvHtmlModel,
                data: [:]
            )
            log.info("subscriptions fetchFeed videos=\(response.results.map(\.videoId))")
            
            // TODO: add settings configuration for filtering these
            // TODO: shorts dont' have dedicated row
            let videos = response.results
                .filter {
                    let isShort = $0.isShort ?? false
                    let isMostRelevant = $0.isMostRelevant ?? false
                    return !isShort && !isMostRelevant
                }
                .map(Mappers.video(from:))
            
            if !videos.isEmpty {
                let section = SubscriptionFeedSection(id: "subscriptions", title: nil, videos: videos)
                return SubscriptionFeed(sections: [section], continuationToken: response.continuationToken)
            } else {
                log.error("Empty video list")
                return SubscriptionFeed(sections: [], continuationToken: nil)
            }
        } catch {
            log.error("AccountSubscriptionsFeedResponse failed: \(String(describing: error), privacy: .public)")
            throw YouTubeServiceError.network(error)
        }
    }

    func fetchMore(continuation: String) async throws -> SubscriptionFeed {
        log.debug("Fetching subscription feed continuation")
        do {
            let videosResponse = try await TVAccountSubscriptionsFeedResponse.Continuation.sendThrowingRequest(
                youtubeModel: client.tvHtmlModel,
                data: [.continuation: continuation]
            )
            
            log.info("subscriptions fetchMore videos=\(videosResponse.results.map(\.id))")
            let channelsResponse = try await TVChannelSubscriptionResponse.sendThrowingRequest(
                youtubeModel: client.tvHtmlModel,
                data: [:]
            )
            log.info("subscriptions fetchChannelSubscription channels=\(channelsResponse.results.keys)")
            
            let videos = videosResponse.results
                .filter {
                    let isShort = $0.isShort ?? false
                    let isMostRelevant = $0.isMostRelevant ?? false
                    return !isShort && !isMostRelevant
                }
                .map { video in
                    var video = video
                    if let channelName = video.channel?.name,
                       let channel = channelsResponse.results[channelName] {
                        video.channel?.thumbnails = channel.thumbnails
                    }
                    return Mappers.video(from: video)
                }
            
            let section = SubscriptionFeedSection(id: "subscription-feed-cont-\(UUID().uuidString)", title: nil, videos: videos)
            return SubscriptionFeed(sections: [section], continuationToken: videosResponse.continuationToken)
        } catch {
            throw YouTubeServiceError.network(error)
        }
    }
}
