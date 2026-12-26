import SwiftUI
import AVKit

/// CLAUDE.md §8: "Use `AVPlayerViewController` wrapped in `UIViewControllerRepresentable` for the
/// video surface. Get free system controls, AirPlay, PiP."
@available(iOS 17.0, *)
struct PlayerSurface: UIViewControllerRepresentable {
    let player: AVPlayer
    let artwork: UIImage?
    var showsControls: Bool = true
    /// **PiP must be triggered explicitly by the user via the AVPlayerViewController PiP button**
    /// — never on app backgrounding. The auto-on-background behavior was disorienting (audio
    /// would continue with a tiny floating window appearing the moment the user switched apps)
    /// and burned battery. The PiP button itself still works because `allowsPictureInPicturePlayback`
    /// stays on. Default is `false` for `entersPiPAutomatically`.
    var entersPiPAutomatically: Bool = false
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        configure(controller)
        context.coordinator.startObserving(
            player: player,
            controller: controller,
            artwork: artwork
        )
        return controller
    }

    func updateUIViewController(
        _ controller: AVPlayerViewController,
        context: Context
    ) {
        configure(controller)
        context.coordinator.update(
            player: player,
            controller: controller,
            artwork: artwork
        )
    }

    static func dismantleUIViewController(
        _ controller: AVPlayerViewController,
        coordinator: Coordinator
    ) {
        coordinator.stopObserving()
    }

    private func configure(_ controller: AVPlayerViewController) {
        controller.player = player
        controller.showsPlaybackControls = showsControls
        controller.canStartPictureInPictureAutomaticallyFromInline =
            entersPiPAutomatically
        controller.allowsPictureInPicturePlayback = true
        // present next/previous buttons on lockscreen
        controller.updatesNowPlayingInfoCenter = false
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject {
        private var itemObservation: NSKeyValueObservation?
        private var artworkTask: Task<Void, Never>?

        private weak var observedPlayer: AVPlayer?
        private weak var controller: AVPlayerViewController?

        private var artwork: UIImage?

        func startObserving(
            player: AVPlayer,
            controller: AVPlayerViewController,
            artwork: UIImage?
        ) {
            self.controller = controller
            self.artwork = artwork
            observe(player)
            refreshArtwork()
        }

        func update(
            player: AVPlayer,
            controller: AVPlayerViewController,
            artwork: UIImage?
        ) {
            self.controller = controller
            self.artwork = artwork
            if observedPlayer !== player {
                observe(player)
            }
            refreshArtwork()
        }

        private func observe(_ player: AVPlayer) {
            itemObservation?.invalidate()
            observedPlayer = player
            itemObservation = player.observe(
                \.currentItem,
                options: [.initial, .new]
            ) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.refreshArtwork()
                }
            }
        }
        
        private var artworkGeneration = 0

        private func refreshArtwork() {
            artworkGeneration += 1
            let generation = artworkGeneration
            artworkTask?.cancel()
            guard let controller,
                  let player = observedPlayer else {
                return
            }
            Self.removeArtwork(from: controller)
            guard let item = player.currentItem else {
                return
            }
            let artwork = artwork
            artworkTask = Task { @MainActor [weak self, weak player, weak controller] in
                let isAudioOnly = await Self.isAudioOnly(item)
                guard let self,
                      let player,
                      let controller,
                      !Task.isCancelled,
                      self.artworkGeneration == generation,
                      player.currentItem === item else {
                    return
                }
                guard isAudioOnly else { return }
                Self.setArtwork(artwork, on: controller)
            }
        }

        func stopObserving() {
            artworkGeneration += 1
            itemObservation?.invalidate()
            itemObservation = nil
            artworkTask?.cancel()
            artworkTask = nil
            observedPlayer = nil
            controller = nil
        }

        // MARK: Artwork

        private static func setArtwork(
            _ artwork: UIImage?,
            on controller: AVPlayerViewController
        ) {
            guard let overlay = controller.contentOverlayView else {
                return
            }
            removeArtwork(from: controller)
            guard let artwork else { return }
            let imageView = UIImageView(image: artwork)
            imageView.contentMode = .scaleAspectFill
            imageView.clipsToBounds = true
            imageView.translatesAutoresizingMaskIntoConstraints = false
            overlay.addSubview(imageView)
            NSLayoutConstraint.activate([
                imageView.topAnchor.constraint(equalTo: overlay.topAnchor),
                imageView.bottomAnchor.constraint(equalTo: overlay.bottomAnchor),
                imageView.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
                imageView.trailingAnchor.constraint(equalTo: overlay.trailingAnchor)
            ])
        }

        private static func removeArtwork(
            from controller: AVPlayerViewController
        ) {
            controller.contentOverlayView?
                .subviews
                .forEach { $0.removeFromSuperview() }
        }

        // MARK: Media Detection

        private static func isAudioOnly(
            _ item: AVPlayerItem
        ) async -> Bool {
            let asset = item.asset
            do {
                let videoTracks = try await asset.loadTracks(
                    withMediaType: .video
                )
                let audioTracks = try await asset.loadTracks(
                    withMediaType: .audio
                )
                return videoTracks.isEmpty && !audioTracks.isEmpty
            } catch {
                return false
            }
        }
    }
}
