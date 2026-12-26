//
//  VideoMetadataStore.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 24/12/2026.
//

import Foundation
import OSLog

actor VideoMetadataStore {
    static let shared = VideoMetadataStore()

    private struct CacheEntry {
        let info: VideoInfo
        let cachedAt: Date
    }

    private let cacheLifetime: TimeInterval = 10 * 60

    private var cache: [String: CacheEntry] = [:]
    private var inFlight: [String: Task<VideoInfo, Error>] = [:]

    private let log = AppLog(subsystem: "com.leshko.freetube", category: "VideoMetadataStore")

    /// Returns cached metadata, joins an existing request, or starts a new request.
    func info(for videoID: String) async throws -> VideoInfo {
        if let entry = cache[videoID],
           Date().timeIntervalSince(entry.cachedAt) < cacheLifetime {
            log.debug("Metadata cache hit: \(videoID, privacy: .public)")
            return entry.info
        }
        if let existingTask = inFlight[videoID] {
            log.debug("Joining metadata request: \(videoID, privacy: .public)")
            return try await existingTask.value
        }
        log.info("Metadata cache miss: \(videoID, privacy: .public)")
        let task = Task {
            try await VideoService().fetchInfo(id: videoID)
        }
        inFlight[videoID] = task
        do {
            let info = try await task.value
            cache[videoID] = CacheEntry(info: info, cachedAt: Date())
            inFlight[videoID] = nil
            return info
        } catch {
            inFlight[videoID] = nil
            throw error
        }
    }
    
    func cachedInfo(for videoID: String) -> VideoInfo? {
        guard let entry = cache[videoID],
              Date().timeIntervalSince(entry.cachedAt) < cacheLifetime else {
            return nil
        }
        return entry.info
    }

    func isCached(_ videoID: String) -> Bool {
        guard let entry = cache[videoID] else { return false }
        return Date().timeIntervalSince(entry.cachedAt) < cacheLifetime
    }

    func removeAll() {
        cache.removeAll()
    }
}
