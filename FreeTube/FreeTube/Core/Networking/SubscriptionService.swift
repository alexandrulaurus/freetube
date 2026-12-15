import Foundation
import OSLog
import YouTubeKit

struct ChannelSubscriptionFeed: Sendable {
    let videos: [Video]
    let continuationToken: String?
}

struct ChannelSubscriptionPage: Sendable {
    let channels: [Channel]
    let continuationToken: String?
}

protocol SubscriptionServicing: Sendable {
    func fetchFeed() async throws -> ChannelSubscriptionFeed
    func fetchSubscriptions() async throws -> [Channel]
    func fetchSubscriptionsPage() async throws -> ChannelSubscriptionPage
    func fetchSubscriptionsMore(continuation: String) async throws -> ChannelSubscriptionPage
    func subscribe(channelID: String) async throws
    func unsubscribe(channelID: String) async throws
}

/// Wraps `AccountSubscriptionsFeedResponse`, `AccountSubscriptionsResponse`,
/// `SubscribeChannelResponse`, `UnsubscribeChannelResponse`.
final class SubscriptionService: SubscriptionServicing {
    private let client: YouTubeKitClient
    private let log = AppLog(subsystem: "com.leshko.freetube", category: "SubscriptionService")

    nonisolated init(client: YouTubeKitClient = .shared) {
        self.client = client
    }

    func fetchFeed() async throws -> ChannelSubscriptionFeed {
        log.info("Fetching channel subscriptions feed")
        throw YouTubeServiceError.notAuthenticated
    }

    func fetchSubscriptions() async throws -> [Channel] {
        try await fetchSubscriptionsPage().channels
    }

    /// First page of the user's subscribed channels. Uses `AccountSubscriptionsResponse`, which
    /// returns up to ~30 channels per page plus a continuation token for the next batch.
    func fetchSubscriptionsPage() async throws -> ChannelSubscriptionPage {
        log.info("[channel-subs] fetchSubscriptionsPage")
        do {
            let response = try await AccountSubscriptionsResponse.sendThrowingRequest(
                youtubeModel: client.model,
                data: [:]
            )
            if response.isDisconnected {
                log.notice("[channel-subs] fetchSubscriptionsPage: response isDisconnected=true")
                throw YouTubeServiceError.notAuthenticated
            }
            let channels = response.results.map(Mappers.channel(from:))
            log.info("[channel-subs] fetchSubscriptionsPage: \(channels.count, privacy: .public) channels, more=\(response.continuationToken != nil, privacy: .public)")
            return ChannelSubscriptionPage(channels: channels, continuationToken: response.continuationToken)
        } catch let error as YouTubeServiceError {
            throw error
        } catch {
            log.error("[channel-subs] fetchSubscriptionsPage failed: \(String(describing: error), privacy: .public)")
            throw YouTubeServiceError.network(error)
        }
    }

    func fetchSubscriptionsMore(continuation: String) async throws -> ChannelSubscriptionPage {
        log.info("[channel-subs] fetchSubscriptionsMore")
        do {
            let response = try await AccountSubscriptionsResponse.Continuation.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.continuation: continuation]
            )
            if response.isDisconnected {
                throw YouTubeServiceError.notAuthenticated
            }
            let channels = response.results.map(Mappers.channel(from:))
            return ChannelSubscriptionPage(channels: channels, continuationToken: response.continuationToken)
        } catch let error as YouTubeServiceError {
            throw error
        } catch {
            log.error("[channel-subs] fetchSubscriptionsMore failed: \(String(describing: error), privacy: .public)")
            throw YouTubeServiceError.network(error)
        }
    }

    /// Subscribes to the channel via YouTubeKit's `SubscribeChannelResponse`. Requires the user
    /// to be signed in (cookies on the model). Surfaces `.notAuthenticated` if YouTube's
    /// response carries `isDisconnected=true`, `.network(_)` for any transport error.
    func subscribe(channelID: String) async throws {
        log.info("[channel-subs] subscribe channelID=\(channelID, privacy: .public)")
        do {
            let response = try await SubscribeChannelResponse.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.browseId: channelID]
            )
            if response.isDisconnected {
                log.notice("[channel-subs] subscribe: response isDisconnected=true (cookies rejected)")
                throw YouTubeServiceError.notAuthenticated
            }
            // Update the local registry so any ChannelScreen rendered after this call shows
            // "Subscribed" — YouTubeKit's `subscribeStatus` parser is unreliable on the modern
            // `pageHeaderRenderer` layout, so we can't depend on the next channel fetch to
            // surface the correct state.
            await MainActor.run { SubscriptionRegistry.shared.add(channelID) }
            log.info("[channel-subs] subscribe OK channelID=\(channelID, privacy: .public)")
        } catch let error as YouTubeServiceError {
            throw error
        } catch {
            log.error("[channel-subs] subscribe failed: \(String(describing: error), privacy: .public)")
            throw YouTubeServiceError.network(error)
        }
    }

    func unsubscribe(channelID: String) async throws {
        log.info("[channel-subs] unsubscribe channelID=\(channelID, privacy: .public)")
        do {
            let response = try await UnsubscribeChannelResponse.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.browseId: channelID]
            )
            if response.isDisconnected {
                log.notice("[channel-subs] unsubscribe: response isDisconnected=true")
                throw YouTubeServiceError.notAuthenticated
            }
            await MainActor.run { SubscriptionRegistry.shared.remove(channelID) }
            log.info("[channel-subs] unsubscribe OK channelID=\(channelID, privacy: .public)")
        } catch let error as YouTubeServiceError {
            throw error
        } catch {
            log.error("[channel-subs] unsubscribe failed: \(String(describing: error), privacy: .public)")
            throw YouTubeServiceError.network(error)
        }
    }
}
