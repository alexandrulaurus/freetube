//
//  WatchTimeTracker.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 20/12/2026.
//


import Foundation
import os

/// Adapted from SmartTubeIOS https://github.com/milika/SmartTubeIOS
@MainActor
public final class WatchTimeTracker {
    private let api: VideoStatsServicing

    private let log = Logger(subsystem: "com.leshko.freetube", category: "WatchTimeTracker")

    /// Adaptive checkpoint intervals.
    private static let checkpointIntervals: [TimeInterval] = [3, 3, 10, 10, 40]

    private nonisolated static let endThresholdFraction = 0.05
    private nonisolated static let startThreshold: TimeInterval = 180
    private static let recordRenewInterval: TimeInterval = 30 * 60

    private var videoId: String = ""
    private var cpn: String = ""
    private var trackingURLs: PlaybackTrackingURLs?
    private var segmentStart: TimeInterval?
    private var recordOpenedAt: Date?
    private var didReportFinal = false

    /// Adaptive checkpoint throttle state.
    private var lastCheckpointAt: Date?
    private var checkpointCount = 0
    
    init(api: VideoStatsServicing? = nil) {
        self.api = api ?? VideoStatsService()
    }

    private struct SessionSnapshot: CustomStringConvertible {
        let videoId: String
        let cpn: String
        let trackingURLs: PlaybackTrackingURLs?
        let segmentStart: TimeInterval?
        let position: TimeInterval
        let duration: TimeInterval

        var description: String {
            """
            SessionSnapshot(
                videoId: \(videoId),
                cpn: \(cpn),
                segmentStart: \(String(describing: segmentStart)),
                position: \(position),
                duration: \(duration)
            )
            """
        }
    }

    // MARK: - Transition (load → new video)
    
    /// Starts tracking a new video session.
    ///
    /// Captures the previous session before resetting the tracker.
    /// Returns an async closure that flushes the previous session.
    ///
    /// The new session is initialized synchronously, independently
    /// of whether the previous session has anything to flush.
    @discardableResult
    public func beginSession(
        videoId: String,
        cpn: String,
        previousPosition: TimeInterval,
        previousDuration: TimeInterval
    ) -> @Sendable () async -> Void {

        let previousSession: SessionSnapshot? = {
            guard !self.videoId.isEmpty else { return nil }

            return SessionSnapshot(
                videoId: self.videoId,
                cpn: self.cpn,
                trackingURLs: self.trackingURLs,
                segmentStart: self.segmentStart,
                position: previousPosition,
                duration: previousDuration
            )
        }()

        self.videoId = videoId
        self.cpn = cpn
        self.trackingURLs = nil
        self.segmentStart = nil
        self.recordOpenedAt = nil
        self.didReportFinal = false
        self.lastCheckpointAt = nil
        self.checkpointCount = 0

        log.notice(
            "beginSession: \(videoId, privacy: .public) cpn=\(cpn.prefix(8), privacy: .public)…"
        )

        guard let previousSession else {
            return {}
        }

        return {
            await self.flush(previousSession)
        }
    }
    
    // MARk: - Tracking URLs update
    
    /// update tracking URLs after fetching more video infos
    public func updateTrackingURLs(trackingURLs: PlaybackTrackingURLs?) {
        guard let urls = trackingURLs else {
            log.warning("Tracking URLs not provided in update")
            return
        }
        self.trackingURLs = urls
    }

    /// Throttled entry point for player time observers.
    public func checkpointIfDue(
        position: TimeInterval,
        duration: TimeInterval
    ) async {
        guard !didReportFinal,
              duration > 0,
              position > 0 else {
            return
        }
        
        // TODO: revisit
        // best effort sync, regardless of checkpoints, the video syncs in the youtube history
        // needs 2 checkpoints for the video to be marked fully watched
        // or 1 checkpoint to be marked as started watching, using 2 for the time being to
        // minimize network requests and avoiding just 1 because having a video history
        // with just started videos is weird
        if checkpointCount > 2 {
            return
        }

        if let last = lastCheckpointAt,
           Date().timeIntervalSince(last) < currentCheckpointInterval {
            return
        }

        lastCheckpointAt = Date()
        checkpointCount += 1

        await checkpoint(
            position: position,
            duration: duration
        )
    }

    public func checkpoint(
        position: TimeInterval,
        duration: TimeInterval,
        paused: Bool = false
    ) async {
        guard !videoId.isEmpty,
              duration > 0,
              !didReportFinal else {
            return
        }

        let vid = videoId
        let localCPN = cpn
        let localURLs = trackingURLs

        let needsNewRecord =
            segmentStart == nil ||
            (recordOpenedAt.map {
                Date().timeIntervalSince($0) > Self.recordRenewInterval
            } ?? true)

        let segStart = segmentStart ?? position
        segmentStart = segStart

        guard segStart < position else {
            log.notice(
                "checkpoint skipped: videoId=\(vid, privacy: .public) segStart=\(segStart) empty segment at \(Int(position))s"
            )
            return
        }

        segmentStart = position

        if needsNewRecord {
            recordOpenedAt = Date()
            await api.ping(playback: Playback(
                videoId: vid,
                cpn: localCPN,
                trackingURLs: localURLs,
                lengthSeconds: duration,
                startPosition: segStart
            ))
        }

        await api.ping(watchTime: WatchTime(
            videoId: vid,
            cpn: localCPN,
            state: paused ? "paused" : "playing",
            trackingURLs: localURLs,
            lengthSeconds: duration,
            segmentStart: segStart,
            segmentEnd: position,
            final: false
        ))
    }

    private func resetCheckpointThrottle() {
        lastCheckpointAt = nil
        checkpointCount = 0
    }
    
    // MARK: - Checkpoint

    /// Returns the interval for the next checkpoint.
    private var currentCheckpointInterval: TimeInterval {
        Self.checkpointIntervals[
            min(checkpointCount, Self.checkpointIntervals.count - 1)
        ]
    }
    
    // MARK: - Flush

    /// Flushes the outstanding segment of a previous session.
    /// Finality is supplied by the caller, not inferred from position.
    /// Flushes the outstanding segment of a previous session.
    private func flush(_ session: SessionSnapshot) async {
        guard session.duration > 0,
              session.position > 0 else {
            return
        }

        let position = session.position
        let duration = session.duration
        let segmentStart = session.segmentStart ?? position

        guard segmentStart < position else {
            log.notice("flush skipped: empty segment session=\(session, privacy: .public)")
            return
        }

        log.notice(
            "flush: session=\(session, privacy: .public) st=\(Int(segmentStart))s et=\(Int(position))s"
        )

        await api.ping(watchTime: WatchTime(
            videoId: session.videoId,
            cpn: session.cpn,
            state: "paused",
            trackingURLs: session.trackingURLs,
            lengthSeconds: duration,
            segmentStart: segmentStart,
            segmentEnd: position,
            final: false
        ))

        await api.ping(watchTime: WatchTime(
            videoId: session.videoId,
            cpn: session.cpn,
            state: "paused",
            trackingURLs: session.trackingURLs,
            lengthSeconds: duration,
            segmentStart: position,
            segmentEnd: position,
            final: true
        ))
    }
}
