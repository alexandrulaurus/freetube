import SwiftUI

@available(iOS 17.0, *)
struct NowPlayingIndicator: View {

    let videoID: String

    @Environment(PlayerStateManager.self) private var player

    private var isPlaying: Bool {
        player.currentVideo?.id == videoID && player.isPlaying
    }

    var body: some View {
        BarPlayingIndicator(
            isPlaying: isPlaying,
            color: .accentColor,
            barCount: 3
        )
        .frame(width: 16, height: 18)
    }
}

@available(iOS 17.0, *)
struct BarPlayingIndicator: View {

    let isPlaying: Bool
    var color: Color = .accentColor
    var barCount: Int = 3

    private let barWidth: CGFloat = 4
    private let spacing: CGFloat = 2
    private let minimumHeight: CGFloat = 4

    var body: some View {
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(0..<max(1, barCount), id: \.self) { index in
                AnimatedBar(
                    isPlaying: isPlaying,
                    color: color,
                    barWidth: barWidth,
                    minimumHeight: minimumHeight
                )
                .id(index)
            }
        }
        .offset(y: -2)
        .frame(height: 18, alignment: .bottom)
    }
}

@available(iOS 17.0, *)
private struct AnimatedBar: View {

    let isPlaying: Bool
    let color: Color
    let barWidth: CGFloat
    let minimumHeight: CGFloat

    @State private var height: CGFloat = 5

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: barWidth, height: height)
            .task(id: isPlaying) {
                guard isPlaying else {
                    withAnimation(.easeOut(duration: 0.2)) {
                        height = minimumHeight
                    }
                    return
                }

                while !Task.isCancelled {
                    let duration = Double.random(in: 0.1...0.3)
                    let newHeight = CGFloat.random(in: 7...20)

                    withAnimation(.easeInOut(duration: duration)) {
                        height = newHeight
                    }

                    try? await Task.sleep(
                        for: .seconds(duration)
                    )
                }
            }
    }
}
