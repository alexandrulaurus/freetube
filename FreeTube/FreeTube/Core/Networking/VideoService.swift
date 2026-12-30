import Foundation
import OSLog
import YouTubeKit

struct VideoInfo: Sendable {
    let video: Video
    let descriptionText: String?
    let likeCount: Int?
    let isLikedByUser: Bool
    let isDislikedByUser: Bool
    let recommended: [Video]
    /// The HLS playlist URL (if available). Per `VideoInfosResponse` docs, this URL is consumable by
    /// `AVPlayer` directly. Prefer it over per-format URLs unless a specific quality is required.
    let streamingURL: URL?
    /// Formats already provided by `VideoInfosResponse` — combined audio+video streams (in `defaultFormats`)
    /// plus adaptive audio-only/video-only streams (in `downloadFormats`). These come from the iOS-client
    /// player endpoint and have direct URLs (no signature cipher), so they work without the player-JS scrape
    /// that `VideoInfosWithDownloadFormatsResponse` requires.
    let formats: [VideoFormat]
    var continuation: String? = nil
    var playbackTrackingURLs: PlaybackTrackingURLs? = nil
}

struct VideoInfoContinuation: Sendable {
    let recommended: [Video]
    var continuation: String? = nil
}

struct VideoInfoWithFormats: Sendable {
    let info: VideoInfo
    let formats: [VideoFormat]
}

/// Tracking URLs returned by the YouTube `/player` or `/watch` endpoint.
/// Pinging these records the video in the user's official YouTube watch history.
/// Mirrors Android's `VideoStatsPlaybackUrl` / `VideoStatsWatchtimeUrl` in MediaServiceCore.
public struct PlaybackTrackingURLs: Sendable {
    /// Fire once (GET) when playback begins — records the view in watch history.
    public let playbackURL: URL
    /// Fire periodically during playback and on stop — records watched intervals.
    public let watchtimeURL: URL
}

protocol VideoServicing: Sendable {
    func fetchInfo(id: String) async throws -> VideoInfo
    func fetchInfoWithFormats(id: String) async throws -> VideoInfoWithFormats
    func fetchMoreInfo(id: String) async throws -> VideoInfo
}

/// Wraps `VideoInfosResponse`, `VideoInfosWithDownloadFormatsResponse`, `MoreVideoInfosResponse`.
final class VideoService: VideoServicing {
    private let client: YouTubeKitClient
    private let log = AppLog(subsystem: "com.leshko.freetube", category: "VideoService")

    nonisolated init(client: YouTubeKitClient = .shared) {
        self.client = client
    }

    func fetchInfo(id: String) async throws -> VideoInfo {
        log.info("fetchInfo[IOS] start id=\(id, privacy: .public)")
        // `VideoInfosResponse` requires a `visitorData` token. Bootstrap may not have completed yet
        // if the user taps a video immediately on launch; ensureVisitorData no-ops when one's already set.
        await client.ensureVisitorData()
        do {
            let response = try await VideoInfosResponse.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.query: id]
            )
            let info = Self.videoInfo(from: response, id: id, recommended: [])
            log.info("fetchInfo[IOS] ok id=\(id, privacy: .public) hls=\(info.streamingURL != nil, privacy: .public) formats=\(info.formats.count, privacy: .public)")
            return info
        } catch {
            log.error("fetchInfo[IOS] FAILED id=\(id, privacy: .public): \(String(describing: error), privacy: .public)")
            await Self.clearSessionIfLoginRequired(error)
            throw YouTubeServiceError.network(error)
        }
    }

    func fetchInfoWithFormats(id: String) async throws -> VideoInfoWithFormats {
        log.info("Fetching video info+formats \(id, privacy: .public)")
        do {
            let response = try await VideoInfosWithDownloadFormatsResponse.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.query: id]
            )
            let info = Self.videoInfo(from: response.videoInfos, id: id, recommended: [])
            let formats = (response.defaultFormats + response.downloadFormats).map(Mappers.format(from:))
            return VideoInfoWithFormats(info: info, formats: formats)
        } catch {
            log.error("VideoInfosWithDownloadFormatsResponse failed: \(String(describing: error), privacy: .public)")
            await Self.clearSessionIfLoginRequired(error)
            throw YouTubeServiceError.streamExtractionFailed
        }
    }

    func fetchMoreInfo(id: String) async throws -> VideoInfo {
        log.info("Fetching more video info \(id, privacy: .public)")
        do {
            let response = try await MoreVideoInfosResponse.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.query: id]
            )
            let recommended = response.recommendedVideos.compactMap { $0 as? YTVideo }.map(Mappers.video(from:))
            let descriptionText = response.videoDescription?.compactMap(\.text).joined()
            let video = Video(
                id: id,
                title: response.videoTitle ?? "",
                channelID: response.channel?.channelId ?? "",
                channelName: response.channel?.name ?? "",
                channelThumbnailURL: Mappers.bestThumbnailURL(response.channel?.thumbnails ?? []),
                thumbnailURL: nil,
                duration: nil,
                viewCount: nil,
                publishedAt: nil,
                descriptionSnippet: descriptionText,
                isLive: false,
                isShort: false
            )
            return VideoInfo(
                video: video,
                descriptionText: descriptionText,
                likeCount: response.likesCount.defaultState.flatMap { Int($0) },
                isLikedByUser: response.authenticatedInfos?.likeStatus == .liked,
                isDislikedByUser: response.authenticatedInfos?.likeStatus == .disliked,
                recommended: recommended,
                streamingURL: nil,
                formats: []
            )
        } catch {
            throw YouTubeServiceError.network(error)
        }
    }
    
    /// Fetches `TVGeneratedPlaylistResponse` for a video
    func fetchGeneratedPlaylistTVHTML5(for videoId: String, playlistId: String?) async throws -> VideoInfo {
        log.info("fetchGeneratedPlaylistTVHTML5 videoId=\(videoId, privacy: .public) playlistId=\(playlistId, privacy: .public)")
        guard let playlistId else {
            log.warning("fetchGeneratedPlaylistTVHTML5 No playlistId provided, cannot fetch info")
            throw YouTubeServiceError.unknown("No playlistId provided, cannot fetch info")
        }
        
        do {
            let response = try await TVGeneratedPlaylistResponse.sendThrowingRequest(
                youtubeModel: client.tvHtmlModel,
                data: [
                    .videoId: videoId,
                    .playlistId: playlistId
                ]
            )
            let recommended = response.recommendedVideos.compactMap { $0 as? YTVideo }.map(Mappers.video(from:))
            let descriptionText = response.videoDescription?.compactMap(\.text).joined()
            let video = Video(
                id: videoId,
                title: response.videoTitle ?? "",
                channelID: response.channel?.channelId ?? "",
                channelName: response.channel?.name ?? "",
                channelThumbnailURL: Mappers.bestThumbnailURL(response.channel?.thumbnails ?? []),
                thumbnailURL: nil,
                duration: nil,
                viewCount: response.viewsCount.fullViewsCount.flatMap { Int($0.replacingOccurrences(of: ",", with: "")) },
                publishedAt: nil,
                descriptionSnippet: descriptionText,
                isLive: false,
                isShort: false,
                playlistId: playlistId
            )
            return VideoInfo(
                video: video,
                descriptionText: descriptionText,
                // TODO: confirm ignored?
                likeCount: response.likesCount.defaultState.flatMap { Int($0.replacingOccurrences(of: ",", with: "")) },
                isLikedByUser: response.authenticatedInfos?.likeStatus == .liked,
                isDislikedByUser: response.authenticatedInfos?.likeStatus == .disliked,
                recommended: recommended,
                streamingURL: nil,
                formats: [],
                continuation: response.recommendedVideosContinuationToken
            )
        } catch {
            throw YouTubeServiceError.network(error)
        }
    }
    
    /// Fetches `TVGeneratedPlaylistResponse.Continuation`
    func fetchMoreGeneratedPlaylistTVHTML5(continuation: String) async throws -> VideoInfoContinuation {
        log.info("fetchMoreGeneratedPlaylistTVHTML5")
        do {
            let response = try await TVGeneratedPlaylistResponse.Continuation.sendThrowingRequest(
                youtubeModel: client.tvHtmlModel,
                data: [
                    .continuation: continuation
                ]
            )
            let recommended = response.results.compactMap { $0 as? YTVideo }.map(Mappers.video(from:))
            return VideoInfoContinuation(recommended: recommended, continuation: response.continuationToken)
        } catch {
            log.error("fetchMoreGeneratedPlaylistTVHTML5 error \(String(describing: error), privacy: .public)")
            throw YouTubeServiceError.network(error)
        }
    }
    
    // MARK: - Cookie hygiene

    /// If the failure looks like YouTube rejecting a stale auth blob, wipe the cookies in Keychain
    /// + `YouTubeModel`. The next user attempt will run anonymously and should succeed. We catch
    /// `LOGIN_REQUIRED` and `UNPLAYABLE` strings emitted by `VideoInfosResponse.decodeJSON`'s guards.
    private static func clearSessionIfLoginRequired(_ error: Error) async {
        let description = String(describing: error)
        let signals = ["LOGIN_REQUIRED", "Login is required", "UNPLAYABLE"]
        guard signals.contains(where: { description.localizedCaseInsensitiveContains($0) }) else { return }
        await SessionManager.shared.handleExpiredSession()
    }

    // MARK: - Mapping helpers

    private static func videoInfo(from response: VideoInfosResponse, id: String, recommended: [Video]) -> VideoInfo {
        let video = Video(
            id: response.videoId ?? id,
            title: response.title ?? "",
            channelID: response.channel?.channelId ?? "",
            channelName: response.channel?.name ?? "",
            channelThumbnailURL: Mappers.bestThumbnailURL(response.channel?.thumbnails ?? []),
            thumbnailURL: Mappers.bestThumbnailURL(response.thumbnails),
            duration: response.lengthSeconds.flatMap { TimeInterval($0) },
            viewCount: response.viewCount.flatMap { Int($0) },
            publishedAt: nil,
            publishedRelative: response.publishedAtRelative,
            descriptionSnippet: response.videoDescription,
            isLive: response.isLive ?? false,
            isShort: false,
            feedbackToken: nil
        )
        let formats = (response.defaultFormats + response.downloadFormats).map(Mappers.format(from:))
        return VideoInfo(
            video: video,
            descriptionText: response.videoDescription,
            likeCount: nil,
            isLikedByUser: false,
            isDislikedByUser: false,
            recommended: recommended,
            streamingURL: response.streamingURL,
            formats: formats,
            playbackTrackingURLs: response.playbackTrackingURLs.map {
                PlaybackTrackingURLs(
                    playbackURL: $0.playbackURL,
                    watchtimeURL: $0.watchtimeURL
                )
            }
        )
    }
}
