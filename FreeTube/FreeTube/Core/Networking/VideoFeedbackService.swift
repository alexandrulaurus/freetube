//
//  VideoFeedbackService.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 31/12/2026.
//

import OSLog
import YouTubeKit

protocol VideoFeedbackServicing: Sendable {
    func sendFeedback(token: String) async throws
}

/// Centralized service for sending feedback. Youtube receives feedback on 1 endpoint `/youtubei/v1/feedback` and the
/// request information is in encoded in the feedback token. Depending on where the feedback token was
/// obtained from (see `FeedbackToken`), the endpoint knows how to process "Remove from watch history", or "Not interested"
final class VideoFeedbackService: VideoFeedbackServicing {
    private let client: YouTubeKitClient
    private let log = AppLog(subsystem: "com.leshko.freetube", category: "VideoFeedbackService")

    nonisolated init(client: YouTubeKitClient = .shared) {
        self.client = client
    }
    
    func sendFeedback(token: String) async throws {
        log.info("sendFeedback(\(token.prefix(10), privacy: .public)...)")
        do {
            let response = try await VideoFeedbackResponse.sendThrowingRequest(
                youtubeModel: client.model,
                data: [.query: token]
            )
            guard !response.isDisconnected else { throw YouTubeServiceError.notAuthenticated }
            guard response.success else { throw YouTubeServiceError.failToSendFeedback }
            log.info("sendFeedback(\(token.prefix(10), privacy: .public)...) success")
        } catch {
            log.error("sendFeedback(\(token.prefix(10), privacy: .public)...) error \(String(describing: error), privacy: .public)")
            throw YouTubeServiceError.unknown(error)
        }
    }
}
