import SwiftUI
import Kingfisher

/// Vertical "feed" video card — used in Home, Subscriptions, Channel videos.
///
/// Set `showsMoreMenu: true` to render the trailing ellipsis Menu (open in browser, copy URL,
/// favorites, add to playlist, downloads) on the metadata row. The Menu sits as a sibling of
/// the card's main tap target so its taps don't trigger `onTap`.
@available(iOS 17.0, *)
struct VideoCard: View {
    let video: Video
    var onTap: () -> Void = {}
    var onFeedbackSent: (() -> Void)? = nil
    var onError: (Error) -> Void = { _ in }
    var showsMoreMenu: Bool = false
    var width: CGFloat? = nil

    /// Channel name plus the playback count and relative upload date. Joined by middle dots so
    /// the line reads naturally and any missing segment is dropped without leaving stray
    /// separators ("Channel" / "Channel • 1.2M views" / "Channel • 1.2M views • 3 days ago").
    private var metadataLine: String {
        let parts = [video.channelName, video.viewCountString, video.publishedRelative ?? ""]
            .filter { !$0.isEmpty }
        return parts.joined(separator: " • ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onTap) {
                thumbnail
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: "\(video.title), \(video.channelName)"))

            // Metadata row is split into its own HStack so the ellipsis Menu can live as a
            // sibling of the title/avatar tap target (which still routes to `onTap`). Nesting
            // the Menu inside the outer Button would route taps to playback instead of to the
            // Menu, since SwiftUI's outer Button consumes the gesture first.
            metadataRow
        }
        .frame(width: width, alignment: .leading)
    }

    private var thumbnail: some View {
        Group {
            if video.playlistId != nil {
                StackedThumbnail {
                    thumbnailImage
                }
            } else {
                thumbnailImage
            }
        }
    }
    
    private var thumbnailImage: some View {
        ZStack(alignment: .bottomTrailing) {
            KFImage(video.thumbnailURL)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: width.map { $0 * 9 / 16 })
                .clipped()

            Text(video.durationString)
                .font(.caption2)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(video.durationColor.opacity(0.75))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .padding(6)
        }
    }

    private var metadataRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onTap) {
                HStack(alignment: .top, spacing: 12) {
                    if let thumbnailURL = video.channelThumbnailURL {
                        KFImage(thumbnailURL)
                            .thumbnail(size: CGSize(width: 36, height: 36)) {
                                Circle().fill(.gray.opacity(0.2))
                            }
                            .resizable()
                            .scaledToFill()
                            .frame(width: 36, height: 36)
                            .clipShape(Circle())
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(video.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)
                        Text(metadataLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showsMoreMenu {
                VideoMoreActionsMenu(video: video, onFeedbackSent: onFeedbackSent, onError: onError)
            }
        }
        .padding(.horizontal, 4)
    }
    
    
    struct StackedThumbnail<Content: View>: View {
        let content: Content

        init(@ViewBuilder content: () -> Content) {
            self.content = content()
        }

        var body: some View {
            ZStack(alignment: .top) {
                // Back layer
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.9))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.black, lineWidth: 1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 0)

                // Middle layer
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.9))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.black, lineWidth: 1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 4)

                // Actual thumbnail
                content
                    .clipShape(
                        RoundedRectangle(cornerRadius: 12)
                    )
                    .padding(.top, 8)
            }
        }
    }

}
