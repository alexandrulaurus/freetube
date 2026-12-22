
import Foundation
import Observation
import SwiftUI

/// Lightweight user preferences stored in `UserDefaults`. Use this for primitive flags only;
/// anything queryable belongs in SwiftData.
@Observable
@MainActor
final class UserPreferences {
    static let shared = UserPreferences()

    @ObservationIgnored
    private let defaults = UserDefaults.standard
    /// Default to 360p on a fresh install — it's the only YouTube format that ships as a single
    /// combined progressive mp4 (itag 18), so downloads complete fast and skip the Swift-side
    /// ffmpeg mux step. Users can bump it higher in Settings.
    var preferredQualityRaw: String {
        didSet { defaults.set(preferredQualityRaw, forKey: "preferredQuality") }
    }
    var alwaysDownloadBeforePlayback: Bool {
        didSet { defaults.set(alwaysDownloadBeforePlayback, forKey: "alwaysDownloadBeforePlayback") }
    }
    var autoplayNext: Bool {
        didSet { defaults.set(autoplayNext, forKey: "autoplayNext") }
    }
    /// When true, `LogFileWriter` opens a new file under `Documents/Logs/` on every app
    /// launch and mirrors the unified-log entries for our subsystem into it. Useful for
    /// capturing diagnostic traces from TestFlight / sideload installs where Console.app
    /// access isn't practical. Defaults off — only a handful of users will ever flip this.
    var logToFile: Bool {
        didSet { defaults.set(logToFile, forKey: "logToFile") }
    }
    /// When true (default), `PlayerStateManager` kicks off a background download of the
    /// next queue item right after the current video starts playing — so Next-tap is
    /// instant. Users who want to save bandwidth (or who tend not to advance through the
    /// queue) can flip this off in Settings.
    var prefetchNextInQueue: Bool {
        didSet { defaults.set(prefetchNextInQueue, forKey: "prefetchNextInQueue") }
    }
    /// Sync watch history on Youtube
    var syncWatchHistory: Bool {
        didSet { defaults.set(syncWatchHistory, forKey: "syncWatchHistory") }
    }
    var restrictedSearchMode: Bool {
        didSet { defaults.set(restrictedSearchMode, forKey: "restrictedSearchMode") }
    }
    var appearanceModeRaw: String {
        didSet { defaults.set(appearanceModeRaw, forKey: "appearanceMode") }
    }
    var downloadCacheLimitRaw: String {
        didSet { defaults.set(downloadCacheLimitRaw, forKey: "downloadCacheLimit") }
    }
    /// `--concurrent-fragments` value passed to yt-dlp. Higher values fetch more DASH/HLS chunks
    /// in parallel within a single download, cutting wall-clock time. Defaults to 4 — a good
    /// balance for cellular and consumer Wi-Fi. Values above 8 risk YouTube rate-limiting.
    var concurrentFragments: Int {
        didSet { defaults.set(concurrentFragments, forKey: "concurrentFragments") }
    }
    /// Persisted playback rate (1.0 = normal speed). Mirrors `AVPlayer.defaultRate`, which is the
    /// value `AVPlayerViewController`'s built-in speed menu writes when the user picks 0.5×/1.5×/2×.
    /// `PlayerStateManager` reads this on init and observes the player's `defaultRate` to write
    /// changes back here — so a relaunch picks up where the last session left off.
    var playbackRate: Double {
        didSet { defaults.set(playbackRate, forKey: "playbackRate") }
    }
    /// yt-dlp `__version__` from the last successful download/load (e.g. `"2026.3.17"`).
    /// Empty until `YtDlpUpdater` has loaded the module at least once. Displayed in Settings so
    /// the user can see what version they're running without opening the device log.
    var ytDlpVersion: String {
        didSet { defaults.set(ytDlpVersion, forKey: "ytDlpVersion") }
    }
    /// UNIX timestamp of the last successful yt-dlp re-download. `Date` itself isn't `AppStorage`-
    /// compatible without a wrapper, so we store the time interval and expose `Date?` below.
    /// Zero means "never refreshed since install" — the launch-time TTL check treats that as
    /// "use whatever's on disk" (the package's first-run download set it up).
    var lastYtDlpUpdateRaw: Double {
        didSet { defaults.set(lastYtDlpUpdateRaw, forKey: "lastYtDlpUpdate") }
    }
    /// JSON-encoded `[RecentFetchURL]` for the "From URL" tab's recents list. Kept as JSON
    /// in `UserDefaults` instead of a SwiftData `@Model` because (a) it's a small bounded
    /// list (capped at 20), (b) the UI only ever reads the whole array, never queries it,
    /// and (c) keeping it in `UserDefaults` matches the rest of this struct's conventions.
    var recentFetchURLsJSON: String {
        didSet { defaults.set(recentFetchURLsJSON, forKey: "recentFetchURLs") }
    }
    var preferredQuality: VideoQuality {
        get { VideoQuality(rawValue: preferredQualityRaw) ?? .auto }
        set { preferredQualityRaw = newValue.rawValue }
    }
    var appearanceMode: AppearanceMode {
        get { AppearanceMode(rawValue: appearanceModeRaw) ?? .system }
        set { appearanceModeRaw = newValue.rawValue }
    }
    var downloadCacheLimit: DownloadCacheLimit {
        get { DownloadCacheLimit(rawValue: downloadCacheLimitRaw) ?? .unlimited }
        set { downloadCacheLimitRaw = newValue.rawValue }
    }
    /// `nil` when yt-dlp has never been refreshed by `YtDlpUpdater` (initial install state).
    var lastYtDlpUpdate: Date? {
        get { lastYtDlpUpdateRaw > 0 ? Date(timeIntervalSince1970: lastYtDlpUpdateRaw) : nil }
        set { lastYtDlpUpdateRaw = newValue?.timeIntervalSince1970 ?? 0 }
    }
    /// Decodes the JSON-backed recent URLs list. Returns an empty array if the stored JSON is
    /// malformed (defensive — corruption shouldn't take down the tab).
    var recentFetchURLs: [RecentFetchURL] {
        get {
            guard let data = recentFetchURLsJSON.data(using: .utf8) else { return [] }
            return (try? JSONDecoder().decode([RecentFetchURL].self, from: data)) ?? []
        }
        set {
            let trimmed = Array(newValue.prefix(20))
            if let data = try? JSONEncoder().encode(trimmed),
               let str = String(data: data, encoding: .utf8) {
                recentFetchURLsJSON = str
            }
        }
    }
    var hideShorts: Bool {
        didSet { defaults.set(hideShorts, forKey: "hideShorts") }
    }
    var hideMostRelevant: Bool {
        didSet { defaults.set(hideMostRelevant, forKey: "hideMostRelevant") }
    }
    /// When `.preferred`, downloads (and playback-time fetches, since those use the same path) are
    /// allowed to run over cellular and pick the value in `preferredQuality`.
    /// When `.audioOnly`, downloads (and playback-time fetches, since those use the same path) are
    /// allowed to run over cellular and pick `.audioOnly`.
    /// When `.disabled`, downloads (and playback-time fetches, since those use the same path) are
    /// not allowed to run over cellular
    /// Default is `.preferred` — permissive — so a fresh install works out of the box on a phone without Wi-Fi.
    /// Users who pay per MB can disable this and the network gate in `DownloadManager.waitForAllowedNetwork`
    /// will throw unitl WI-FI comes back
    var cellularDownloadPolicyRaw: String {
        didSet { defaults.set(cellularDownloadPolicyRaw, forKey: "cellularDownloadPolicyRaw") }
    }
    var cellularDownloadPolicy: CellularDownloadPolicy {
        get { CellularDownloadPolicy(rawValue: cellularDownloadPolicyRaw) ?? .preferred }
        set { cellularDownloadPolicyRaw = newValue.rawValue }
    }
    
    private init() {
        let defaults = UserDefaults.standard

        preferredQualityRaw = defaults.string(forKey: "preferredQuality") ?? VideoQuality.p360.rawValue
        alwaysDownloadBeforePlayback = defaults.object(forKey: "alwaysDownloadBeforePlayback") as? Bool ?? false
        autoplayNext = defaults.object(forKey: "autoplayNext") as? Bool ?? true
        logToFile = defaults.object(forKey: "logToFile") as? Bool ?? false
        prefetchNextInQueue = defaults.object(forKey: "prefetchNextInQueue") as? Bool ?? true
        syncWatchHistory = defaults.object(forKey: "syncWatchHistory") as? Bool ?? true
        restrictedSearchMode = defaults.object(forKey: "restrictedSearchMode") as? Bool ?? false
        appearanceModeRaw = defaults.string(forKey: "appearanceMode") ?? AppearanceMode.system.rawValue
        downloadCacheLimitRaw = defaults.string(forKey: "downloadCacheLimit") ?? DownloadCacheLimit.unlimited.rawValue
        concurrentFragments = defaults.object(forKey: "concurrentFragments") as? Int ?? 4
        playbackRate = defaults.object(forKey: "playbackRate") as? Double ?? 1.0
        ytDlpVersion = defaults.string(forKey: "ytDlpVersion") ?? ""
        lastYtDlpUpdateRaw = defaults.double(forKey: "lastYtDlpUpdate")
        recentFetchURLsJSON = defaults.string(forKey: "recentFetchURLs") ?? "[]"
        hideShorts = defaults.object(forKey: "hideShorts") as? Bool ?? true
        hideMostRelevant = defaults.object(forKey: "hideMostRelevant") as? Bool ?? true
        cellularDownloadPolicyRaw = defaults.string(forKey: "cellularDownloadPolicyRaw") ?? CellularDownloadPolicy.preferred.rawValue
    }
}

/// One entry in the recent-URLs list shown on the "From URL" tab. Stored as JSON inside
/// `UserPreferences.recentFetchURLsJSON`. We cap the list at 20 entries — anything older
/// gets dropped on insert.
///
/// **State the row needs to render across app launches:** URL, title, extractor, remote
/// thumbnail URL (Kingfisher caches the bitmap on disk), and the local file path of any
/// completed download. The `URLDownloadManager.jobs` dict is in-memory only, so any
/// completed download we want to preserve across launches has to write its file path here.
struct RecentFetchURL: Codable, Hashable, Identifiable, Sendable {
    /// The URL string the user typed/pasted, unmodified. Used as identity so re-fetching the
    /// same URL bubbles its entry to the top instead of creating a duplicate.
    let url: String
    /// Title from the last successful probe of this URL. Optional — the entry exists from
    /// the moment the URL is submitted, but the title isn't known until probe completes.
    var title: String?
    /// Source/extractor name (e.g. "Youtube", "Vimeo") for the small badge in the UI.
    var extractor: String?
    /// Remote thumbnail URL from the probe. Rendered by `KFImage` which caches the bitmap on disk so
    /// the row keeps showing the thumb even when the user is offline.
    var thumbnailURL: String?
    /// File-system path (under Documents) of the completed download. `nil` while
    /// the URL has been probed but not yet downloaded. We persist the relative filename
    /// rather than the absolute path because the iOS container path can change across
    /// reinstalls — `URLDownloadManager.fileURL(for:)` re-resolves the absolute path.
    var localFilename: String?
    var lastUsedAt: Date

    var id: String { url }
}

/// Caps the total on-disk size of downloaded videos. When the cache exceeds the limit after a
/// new download lands, the oldest entries are evicted (by `downloadedAt`) until total bytes fit.
enum DownloadCacheLimit: String, CaseIterable, Identifiable {
    case gb1, gb5, gb10, unlimited

    var id: String { rawValue }

    /// `nil` means "no cap — keep downloading until the device runs out of storage".
    var bytes: Int64? {
        switch self {
        case .gb1: return 1 * 1_073_741_824
        case .gb5: return 5 * 1_073_741_824
        case .gb10: return 10 * 1_073_741_824
        case .unlimited: return nil
        }
    }

    var displayName: String {
        switch self {
        case .gb1: return "1 GB"
        case .gb5: return "5 GB"
        case .gb10: return "10 GB"
        case .unlimited: return "Unlimited"
        }
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum CellularDownloadPolicy: String, CaseIterable, Identifiable, Sendable {
    var id: String { rawValue }
    case disabled
    case preferred
    case audioOnly
    
    var displayName: String {
        switch self {
        case .disabled: return "Disabled"
        case .preferred: return "As Wi-Fi"
        case .audioOnly: return "Audio only"
        }
    }
}
