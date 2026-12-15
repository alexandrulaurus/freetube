//
//  SubscriptionFeedScreen.swift
//  FreeTube
//
//  Created by Alexandru Laurus on 15/12/2026.
//

import SwiftUI
import SwiftData

@available(iOS 17.0, *)
struct SubscriptionFeedScreen: View {
    @State private var model = SubscriptionFeedViewModel()
    @Environment(PlayerStateManager.self) private var player
    @Environment(\.modelContext) private var modelContext
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    subscriptionFeed
                }
            }
            .navigationTitle("Subscriptions")
            .refreshable {
                await model.refresh()
            }
            .task {
                if model.sections.isEmpty { await model.load() }
            }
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
    private var subscriptionFeed: some View {
        List {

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
                if let title = section.title {
                    SectionHeader(title: title)
                        .listRowInsets(EdgeInsets(top: 12, leading: 0, bottom: 0, trailing: 0))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }

                ForEach(section.videos) { video in
                    VideoCard(video: video, onTap: { player.load(video) }, showsMoreMenu: true)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 12, trailing: 0))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .onAppear {
                            guard section.id == model.sections.last?.id else { return }
                            guard section.videos.suffix(5).contains(where: { $0.id == video.id }) else { return }
                            guard model.continuationToken != nil, !model.isLoading else { return }
                            Task { await model.loadMore() }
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
}
