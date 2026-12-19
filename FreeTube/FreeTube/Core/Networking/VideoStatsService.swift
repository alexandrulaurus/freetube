//
//  VideoStatsService.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 21/12/2026.
//

import Foundation
import OSLog
import YouTubeKit

protocol VideoStatsServicing: Sendable {
    func ping(playback: Playback) async
    func ping(watchTime: WatchTime) async
}

/// Account-bound session params YouTube mints into the `playbackTracking` URLs.
/// Without all three the stats server silently drops the ping (Android bails out too).
public struct TrackingSession: Sendable {
    let eventId: String
    let visitorMonitoring: String
    let ofParam: String
    let playlistId: String?
}

public struct Playback: Sendable, CustomStringConvertible {
    /// The YouTube video ID being watched.
    let videoId: String

    /// The Client Playback Nonce for this session (see `generateCPN()`).
    let cpn: String

    /// Tracking URLs from the player response; the `ei`/`vm`/`of` session
    /// params are extracted from them. Without those params the ping cannot be credited.
    let trackingURLs: PlaybackTrackingURLs?

    /// Total video duration in seconds (`len`).
    let lengthSeconds: TimeInterval

    /// Playhead position (seconds) the watch record starts at (`cmt`).
    let startPosition: TimeInterval

    public var description: String {
        """
        PlaybackStart(
            videoId: \(videoId),
            cpn: \(cpn),
            trackingURLs: \(String(describing: trackingURLs)),
            lengthSeconds: \(lengthSeconds),
            startPosition: \(startPosition)
        )
        """
    }
    
    public var descriptionMin: String {
        """
        PlaybackStart(
            videoId: \(videoId),
            cpn: \(cpn),
            lengthSeconds: \(lengthSeconds),
            startPosition: \(startPosition)
        )
        """
    }
}

public struct WatchTime: Sendable, CustomStringConvertible {
    /// The YouTube video ID being watched.
    let videoId: String

    /// The same Client Playback Nonce used in `reportPlaybackStarted`.
    let cpn: String

    /// Playing/paused depending on video state. Can be omitted; kept for documentation.
    let state: String

    /// Tracking URLs from the player response (source of `ei`/`vm`/`of`).
    let trackingURLs: PlaybackTrackingURLs?

    /// Total video duration in seconds (`len`).
    let lengthSeconds: TimeInterval

    /// Playhead position (seconds) when the current play segment began (`st`).
    let segmentStart: TimeInterval

    /// Playhead position (seconds) when the current play segment ended (`et`/`cmt`).
    let segmentEnd: TimeInterval

    /// Video is not playing anymore due to a context switch (pause doesn't apply) (`final=1`).
    let final: Bool

    public var description: String {
        """
        PlaybackTime(
            videoId: \(videoId),
            state: \(state),
            cpn: \(cpn),
            trackingURLs: \(String(describing: trackingURLs)),
            lengthSeconds: \(lengthSeconds),
            segmentStart: \(segmentStart),
            segmentEnd: \(segmentEnd),
            final: \(final)
        )
        """
    }
    
    public var descriptionMin: String {
        """
        PlaybackTime(
            videoId: \(videoId),
            state: \(state),
            cpn: \(cpn),
            lengthSeconds: \(lengthSeconds),
            segmentStart: \(segmentStart),
            segmentEnd: \(segmentEnd),
            final: \(final)
        )
        """
    }
}

final class VideoStatsService: VideoStatsServicing {
    private let client: YouTubeKitClient
    private let log = AppLog(subsystem: "com.leshko.freetube", category: "VideoStatsService")

    nonisolated init(client: YouTubeKitClient = .shared) {
        self.client = client
    }
    
    // MARK: - Playback Tracking (Watch History)
    
    /// Generates a Client Playback Nonce (CPN) — a random 16-character base64url string.
    /// YouTube uses this to attribute a view to an account and record it in watch history.
    /// Must be generated once per playback session and used in every tracking ping.
    public static func generateCPN() -> String {
        let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        let chars = Array(alphabet)
        return String((0..<16).map { _ in chars[Int.random(in: 0..<chars.count)] })
    }
    
    /// Fires `videostatsPlaybackUrl` to record the video start in the user's YouTube watch history.
    /// Must be called once when AVPlayerItem becomes `readyToPlay`.
    /// Mirrors Android's `TrackingApi.createWatchRecord` in MediaServiceCore.
    /// - Parameters:
    ///   - playback: `Playback` object representing start of playback
    func ping(playback: Playback) async {
        guard let trackingURLs = playback.trackingURLs,
              let session = Self.trackingSession(from: trackingURLs) else {
            log.warning("ping playback skipped due to missing/malformed tracking urls playbackStart=\(playback)")
            return
        }
        
        let params: [String: String] = [
            "docid": playback.videoId,
            "len": Self.formatSeconds(playback.lengthSeconds),
            "cmt": Self.formatSeconds(playback.startPosition),
            "cpn": playback.cpn,
        ]
        await pingStatsEndpoint("playback", session: session, params: params)
    }
    
    /// Fires `videostatsWatchtimeUrl` to record a watched interval in the user's YouTube watch history.
    /// Must be preceded by `reportPlaybackStarted` — YouTube ignores standalone watchtime pings.
    /// Mirrors Android's `TrackingApi.updateWatchTime` in MediaServiceCore.
    /// - Parameters:
    ///     - watchTime: `WatchTime` object representing a section played of the video
    func ping(watchTime: WatchTime) async {
        guard let trackingURLs = watchTime.trackingURLs,
              let session = Self.trackingSession(from: trackingURLs) else {
            log.warning("sync playbackTime skipped due to missing tracking urls")
            return
        }
        
        var params: [String: String] = [
            "docid": watchTime.videoId,
            "state": watchTime.state,
            "len": Self.formatSeconds(watchTime.lengthSeconds),
            "st": Self.formatSeconds(watchTime.segmentStart),
            "et": Self.formatSeconds(watchTime.segmentEnd),
            "cmt": Self.formatSeconds(watchTime.segmentEnd),
            "cpn": watchTime.cpn,
        ]
        if watchTime.final { params["final"] = "1" }
        await pingStatsEndpoint("watchtime", session: session, params: params)
    }
    
    /// Builds and fires a YouTube stats ping, always against `www.youtube.com`, and not
    /// `s.youtube.com` which playbacktracking urls come with in `/player` (video infos) request
    private func pingStatsEndpoint(
        _ endpoint: String,
        session: TrackingSession,
        params: [String: String]
    ) async {
        var comps = URLComponents(string: "https://www.youtube.com/api/stats/\(endpoint)")!
        var items = [
            URLQueryItem(name: "ns", value: "yt"),
            URLQueryItem(name: "ver", value: "2"),
        ]
        items += params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        items += [
            URLQueryItem(name: "ei", value: session.eventId),
            URLQueryItem(name: "vm", value: session.visitorMonitoring),
            URLQueryItem(name: "of", value: session.ofParam),
        ]
        if let plid = session.playlistId {
            items.append(URLQueryItem(name: "plid", value: plid))
        }
        comps.queryItems = items
        guard comps.url != nil else {
            log.error("pingStatsEndpoint: failed to build URL for \(endpoint, privacy: .public)")
            return
        }
        let sortedParams = params
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: ", ")
        
        do {
            let headers: () -> HeadersList = {
                return HeadersList(
                    url: URL(string: "https://www.youtube.com/api/stats/\(endpoint)")!,
                    method: .GET,
                    headers: [
                        .init(name: "Accept", content: "*/*"),
                        .init(name: "Accept-Encoding", content: "gzip, deflate, br"),
                        .init(name: "Host", content: "www.youtube.com"),
                        .init(name: "User-Agent", content: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.2 Safari/605.1.15"),
                        .init(name: "Accept-Language", content: "\(self.client.model.selectedLocale);q=0.9"),
                        .init(name: "Origin", content: "https://www.youtube.com/"),
                        .init(name: "Referer", content: "https://www.youtube.com/")
                    ],
                    customHeaders: [
                        "X-Goog-Visitor-Id": .visitorData
                    ],
                    parameters: items.map {
                        return HeadersList.ParameterToAdd(name: $0.name, content: $0.value!)
                    }
                )
            }
            client.model.customHeadersFunctions[endpoint] = headers
//            client.model.dumpCustomRequest[endpoint] = true
            await client.ensureVisitorData()
            if endpoint == "watchtime" {
                try await VideoStatsWatchtimeResponse.sendThrowingRequest(
                    youtubeModel: client.model,
                    data: [:]
                )
            } else if endpoint == "playback" {
                try await VideoStatsPlaybackResponse.sendThrowingRequest(
                    youtubeModel: client.model,
                    data: [:]
                )
            }
            log.info("pingStatsEndpoint: success videoId=\(params["docid"]) endpoint=\(endpoint) params=\(sortedParams)")
        } catch {
            // silent failure, watch history pinging is not guaranteed
            log.error("pingStatsEndpoint: failed videoId=\(params["docid"]) endpoint=\(endpoint) params=\(sortedParams) error=\(error.localizedDescription)")
        }
    }


    
    // MARK: - Tracking URL helpers

    /// Extracts `ei`/`vm`/`of`/`plid` from the watchtime tracking URL.
    /// Mirrors Android's `VideoInfo.parseTrackingParams`.
    static func trackingSession(from urls: PlaybackTrackingURLs?) -> TrackingSession? {
        guard let urls,
            let items = URLComponents(url: urls.watchtimeURL, resolvingAgainstBaseURL: false)?.queryItems
        else { return nil }
        func value(_ name: String) -> String? {
            items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let ei = value("ei"), let vm = value("vm"), let of = value("of") else { return nil }
        return TrackingSession(eventId: ei, visitorMonitoring: vm, ofParam: of, playlistId: value("plid"))
    }

    static func formatSeconds(_ seconds: TimeInterval) -> String {
        String(format: "%.3f", max(0, seconds))
    }
}
