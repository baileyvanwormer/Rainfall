import MediaPlayer
import UIKit

/// Lock screen and Control Center (RF-501).
///
/// Play/pause and skip map to the session, not to tracks: skip jumps to the next block (RF-104).
@MainActor
final class NowPlayingController {
    var onPlay: () -> Void = {}
    var onPause: () -> Void = {}
    var onToggle: () -> Void = {}
    var onSkip: () -> Void = {}

    private lazy var focusArtwork = Self.artwork(top: Palette.rainBlue, bottom: Palette.mist, symbol: "sun.max")
    private lazy var breakArtwork = Self.artwork(top: Palette.deepNight, bottom: Palette.dusk, symbol: "cloud.rain")

    init() {
        let commands = MPRemoteCommandCenter.shared()
        commands.playCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.onPlay() }
            return .success
        }
        commands.pauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.onPause() }
            return .success
        }
        commands.togglePlayPauseCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.onToggle() }
            return .success
        }
        commands.nextTrackCommand.addTarget { [weak self] _ in
            MainActor.assumeIsolated { self?.onSkip() }
            return .success
        }
        commands.previousTrackCommand.isEnabled = false
        commands.changePlaybackPositionCommand.isEnabled = false
        commands.skipForwardCommand.isEnabled = false
        commands.skipBackwardCommand.isEnabled = false
    }

    func update(session: ActiveSession, now: Date) {
        let isFocus = session.kind == .focus
        var info: [String: Any] = [
            // v1 has no track credits: the lock screen names the block and genre instead.
            MPMediaItemPropertyTitle: isFocus ? "Focus" : session.blockLabel,
            MPMediaItemPropertyArtist: isFocus ? "Rainfall · \(session.genre.displayName)" : "Rainfall · Rain",
            // RF-406: session progress on the lock screen, e.g. "Loop 2 of 4 · 1 hr 40 min left".
            MPMediaItemPropertyAlbumTitle: session.progressSummary(at: now),
            MPMediaItemPropertyPlaybackDuration: session.blockDuration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: session.elapsed(at: now),
            MPNowPlayingInfoPropertyPlaybackRate: session.isPaused ? 0.0 : 1.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        info[MPMediaItemPropertyArtwork] = isFocus ? focusArtwork : breakArtwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = session.isPaused ? .paused : .playing
    }

    func clear() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    private static func artwork(top: RGB, bottom: RGB, symbol: String) -> MPMediaItemArtwork {
        let size = CGSize(width: 600, height: 600)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let colors = [UIColor(top.color).cgColor, UIColor(bottom.color).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            let config = UIImage.SymbolConfiguration(pointSize: 180, weight: .ultraLight)
            if let glyph = UIImage(systemName: symbol, withConfiguration: config)?
                .withTintColor(UIColor(Palette.cloud.color), renderingMode: .alwaysOriginal) {
                glyph.draw(at: CGPoint(x: (size.width - glyph.size.width) / 2, y: (size.height - glyph.size.height) / 2))
            }
        }
        return MPMediaItemArtwork(boundsSize: size) { _ in image }
    }
}
