//
//  VideoMetadataPrefetcher.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 24/12/2026.
//

import Foundation
import OSLog

actor VideoMetadataPrefetcher {
    static let shared = VideoMetadataPrefetcher()

    private let store: VideoMetadataStore
    private let maxConcurrentRequests = 4
    private let maxPendingRequests = 30

    private var pending: [String] = []
    private var queued = Set<String>()
    private var active = Set<String>()

    private let log = AppLog( subsystem: "com.leshko.freetube", category: "VideoMetadataPrefetcher")

    init(store: VideoMetadataStore = .shared) {
        self.store = store
    }

    /// Enqueues metadata prefetching. Repeated IDs are ignored.
    func enqueue(videoID: String) async {
        guard !active.contains(videoID),
              !queued.contains(videoID),
              !(await store.isCached(videoID)) else {
            return
        }
        // Bound memory and avoid spending requests on rows that are far behind.
        if pending.count >= maxPendingRequests {
            let dropped = pending.removeFirst()
            queued.remove(dropped)
            log.debug("Dropped pending metadata request: \(dropped, privacy: .public)")
        }
        pending.append(videoID)
        queued.insert(videoID)
        startPendingRequests()
    }

    private func startPendingRequests() {
        while active.count < maxConcurrentRequests,
              !pending.isEmpty {
            let videoID = pending.removeFirst()
            queued.remove(videoID)
            active.insert(videoID)
            Task { await fetch(videoID: videoID) }
        }
    }

    private func fetch(videoID: String) async {
        do {
            _ = try await store.info(for: videoID)
            log.debug("Prefetched metadata: \(videoID, privacy: .public)")
        } catch {
            log.warning(
                "Metadata prefetch failed: \(videoID, privacy: .public) - \(error.localizedDescription, privacy: .public)"
            )
        }
        active.remove(videoID)
        startPendingRequests()
    }
}
