import SwiftUI
import SwiftData

/// **Search** tab. The bottom bar's primary tab; combines three things in one screen:
///   1. A search field (native `.searchable` on iOS/iPadOS, inline capsule on Mac).
///   2. A "Recent searches" section showing the last 10 queries with a Clear button.
///   3. The home video feed below.
///
/// **Flip between modes** by inspecting `searchModel.query` and `searchModel.results`:
///   - Empty query + no results → render the recents + home feed list.
///   - Non-empty query or any results / suggestions / spinner → render `SearchContent`.
/// Clearing the search field automatically returns to the recents+feed view.
///
/// **Mac runtime** gets a custom inline search field above the content via
/// `MacInlineSearchField`, because SwiftUI's `.searchable` collapses to a trailing toolbar
/// button on Designed-for-iPad-on-Mac and real Catalyst, which is awkward at desktop widths.
/// iOS/iPadOS uses the native `.searchable` modifier as usual.
@available(iOS 17.0, *)
struct HomeScreen: View {
    @State private var model = HomeViewModel()
    @State private var searchModel = SearchViewModel()
    @State private var scrollPosition: Video.ID?
    @State private var hasPlayedScrollHint = false
    @State private var shelfWidth: CGFloat = 0
    @Environment(PlayerStateManager.self) private var player
    @Environment(\.modelContext) private var modelContext

    /// Recent search queries — same store the previous Search tab used. Stays here so the
    /// host can do the upsert in `runSearch` (the field's submit fires on this view).
    @Query(sort: \SearchHistoryEntry.searchedAt, order: .reverse) private var history: [SearchHistoryEntry]

    private var isSearchActive: Bool {
        !searchModel.query.trimmingCharacters(in: .whitespaces).isEmpty
            || searchModel.results != nil
            || !searchModel.suggestions.isEmpty
            || searchModel.isLoading
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if MacIntegration.isRunningOnMac {
                    MacInlineSearchField(query: $searchModel.query) {
                        Task { await runSearch() }
                    }
                }

                Group {
                    if isSearchActive {
                        SearchContent(model: searchModel) {
                            Task { await runSearch() }
                        }
                    } else {
                        homeFeed
                    }
                }
            }
            .navigationTitle("Home")
            .modifier(ConditionalSearchable(
                text: $searchModel.query,
                enabled: !MacIntegration.isRunningOnMac,
                prompt: "Search YouTube"
            ))
            .onSubmit(of: .search) {
                Task { await runSearch() }
            }
            // When the user clears the search field (binding flips to empty), drop the
            // previous results + suggestions so the home feed re-renders cleanly.
            .onChange(of: searchModel.query) { _, newValue in
                if newValue.trimmingCharacters(in: .whitespaces).isEmpty {
                    searchModel.clearResults()
                }
            }
            .refreshable {
                if isSearchActive {
                    await searchModel.submit()
                } else {
                    await model.refresh()
                }
            }
            .task {
                if model.sections.isEmpty { await model.load() }
            }
            // Reload the home feed whenever the auth status flips. After sign-in the
            // YouTubeModel has cookies attached, so `HomeScreenResponse` returns the user's
            // personalized feed (subscriptions, watch history hints, etc.) instead of the
            // anonymous discovery grid.
            .onChange(of: AuthState.shared.status, initial: false) { _, _ in
                Task { await model.refresh() }
            }
            .errorToast($model.errorState)
        }
    }

    /// The idle (non-searching) view: last 10 search queries on top, then the home video
    /// feed. Single `List` with `.plain` style so the recents section and the feed share
    /// row recycling and scroll smoothly together.
    @ViewBuilder
    private var homeFeed: some View {
        List {
            if !history.isEmpty {
                recentSearchesSection
            }

            if model.sections.isEmpty && !model.isLoading {
                EmptyStateView(
                    systemImage: "play.rectangle.on.rectangle",
                    title: "Nothing here yet",
                    message: "Pull to refresh or sign in to see your home feed."
                )
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }

            ForEach(model.sections) { section in
                VStack(alignment: .leading, spacing: 12) {
                    if let title = section.title {
                        SectionHeader(title: title)
                            .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 0, trailing: 0))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(section.videos) { video in
                                let handleVideoTap: () -> Void = {
                                    if video.playlistId != nil {
                                        player.load(video, contextOverride: .recommendedPlaylist)
                                    } else {
                                        player.load(video)
                                    }
                                }
                                let handleVideoError: (Error) -> Void = { error in
                                    model.errorState = ErrorState(from: error)
                                }
                                let handleFeedbackSent: (() -> Void)? = {
                                    withAnimation {
                                        model.removeVideo(id: video.id)
                                    }
                                }
                                VideoCard(
                                    video: video,
                                    onTap: handleVideoTap,
                                    onFeedbackSent: handleFeedbackSent,
                                    onError: handleVideoError,
                                    showsMoreMenu: true,
                                    width: max(0, shelfWidth - 12)
                                )
                                .id(video.id)
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                                .onAppear {
                                    prefetchPlaylistMetadataIfNeeded(video: video)
                                    loadNextPageIfNeeded(video: video, section: section)
                                }
                            }
                            
                            if section.isLoadingMore {
                                ProgressView()
                                    .frame(width: 60, height: 180)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .padding(.horizontal, 6)
                    .clipped()
                    .scrollPosition(id: $scrollPosition, anchor: .leading)
                    .task(id: section.id) {
                        guard section.id == model.sections.first?.id,
                              !hasPlayedScrollHint,
                              let firstVideo = section.videos.first,
                              section.videos.count > 1 else {
                            return
                        }
                        hasPlayedScrollHint = true
                        try? await Task.sleep(for: .milliseconds(1000))
                        guard !Task.isCancelled else { return }
                        withAnimation(.easeInOut(duration: 0.4)) {
                            scrollPosition = section.videos[1].id
                        }
                        try? await Task.sleep(for: .milliseconds(500))
                        guard !Task.isCancelled else { return }
                        withAnimation(.spring(response: 0.6, dampingFraction: 0.65)) {
                            scrollPosition = firstVideo.id
                        }
                    }
                }
                .background {
                    GeometryReader { geometry in
                        Color.clear
                            .onAppear {
                                shelfWidth = geometry.size.width
                            }
                            .onChange(of: geometry.size.width) { _, newWidth in
                                shelfWidth = newWidth
                            }
                    }
                }
                .padding(.vertical, 8)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .onAppear {
                    if section.videos.isEmpty {
                        Task { await model.loadSection(id: section.id) }
                    }
                }
            }

            if model.isLoading {
                LoadingView()
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
    }

    /// "Recent searches" pinned above the home feed. Caps at the 10 most-recent entries
    /// so the section doesn't push the feed below the fold on a long-tail history.
    /// Per-row swipe-to-delete and a section-level Clear button cover the two grooming
    /// cases. Tapping a row populates the search field and re-runs the search.
    @ViewBuilder
    private var recentSearchesSection: some View {
        let recent = Array(history.prefix(10))
        Section {
            ForEach(recent) { entry in
                Button {
                    searchModel.query = entry.query
                    Task { await runSearch() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(.secondary)
                        Text(entry.query)
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                }
                .buttonStyle(.plain)
                .listRowSeparator(.hidden)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        modelContext.delete(entry)
                        try? modelContext.save()
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        } header: {
            HStack {
                Text("Recent searches")
                Spacer()
                Button("Clear", role: .destructive) {
                    for entry in history { modelContext.delete(entry) }
                    try? modelContext.save()
                }
                .font(.caption)
                .buttonStyle(.plain)
                .textCase(nil)
            }
        }
    }

    /// Persists the trimmed query to history (upsert by query string) then fires
    /// `searchModel.submit()`. Same logic the dedicated Search tab used to run.
    private func runSearch() async {
        let trimmed = searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let existing = history.first(where: { $0.query == trimmed }) {
            existing.searchedAt = .now
        } else {
            modelContext.insert(SearchHistoryEntry(query: trimmed))
        }
        try? modelContext.save()
        await searchModel.submit()
    }
    
    private func loadNextPageIfNeeded(
        video: Video,
        section: HomeFeedSection
    ) {
        guard section.videos.last?.id == video.id else { return }
        Task { await model.loadSection(id: section.id) }
    }
    
    private func prefetchPlaylistMetadataIfNeeded(video: Video) {
        // youtube mixes or radios (generated playlists) have missing metadata (channel, video metadata ie. views)
        // so for those issue prefetch requests to store those missing details so that tapping on a
        // video card of type mix will have those details ready (or at least fetching) to be presented
        if video.playlistId != nil  {
             model.prefetchMetadata(for: video)
        }
    }
}
