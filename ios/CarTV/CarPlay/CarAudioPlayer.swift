import AVFoundation
import MediaPlayer
import UIKit

/// Audio-only playback for CarPlay (CarPlay apps may not show video).
/// Publishes Now Playing info and handles the car's play / pause / next / previous buttons.
@MainActor
final class CarAudioPlayer {
    static let shared = CarAudioPlayer()

    private let player = AVPlayer()
    private(set) var list: [Channel] = []
    private(set) var index = 0
    private var artwork: MPMediaItemArtwork?
    private var statusObservation: NSKeyValueObservation?
    var onChange: (() -> Void)?

    var current: Channel? { list.indices.contains(index) ? list[index] : nil }
    var isPlaying: Bool { player.rate != 0 }

    private init() {
        player.allowsExternalPlayback = false
        setupRemoteCommands()
    }

    func play(_ list: [Channel], at index: Int) {
        guard list.indices.contains(index) else { return }
        self.list = list
        self.index = index
        start()
    }

    func step(_ delta: Int) {
        guard list.count > 1 else { return }
        index = (index + delta + list.count) % list.count
        start()
    }

    func pause() { player.pause(); updateNowPlaying() }
    func resume() {
        if player.currentItem == nil { start() } else { player.play() }
        updateNowPlaying()
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func start() {
        guard let ch = current,
              let url = URL(string: ch.url) ?? URL(string: ch.url.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "")
        else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)

        var headers: [String: String] = [:]
        if let ua = ch.userAgent { headers["User-Agent"] = ua }
        if let ref = ch.referrer { headers["Referer"] = ref }
        let asset = AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        statusObservation = item.observe(\.status) { [weak self] _, _ in
            Task { @MainActor in self?.updateNowPlaying() }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        PlaylistStore.shared.markPlayed(ch)

        artwork = nil
        updateNowPlaying()
        loadArtwork(for: ch)
        onChange?()
    }

    private func updateNowPlaying() {
        guard let ch = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: ch.name,
            MPMediaItemPropertyArtist: ch.group.isEmpty ? "CarTV" : ch.group,
            MPNowPlayingInfoPropertyIsLiveStream: ch.duration <= 0,
            MPNowPlayingInfoPropertyPlaybackRate: player.rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtwork(for ch: Channel) {
        Task {
            guard let image = await LogoCache.image(for: ch.logo), current?.id == ch.id else { return }
            artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            updateNowPlaying()
        }
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying ? self.pause() : self.resume()
            }
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.step(1) }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.step(-1) }; return .success }
    }
}

/// Small in-memory cache for channel logos (tvg-logo).
enum LogoCache {
    @MainActor private static var cache: [String: UIImage] = [:]

    @MainActor
    static func image(for urlString: String) async -> UIImage? {
        guard !urlString.isEmpty, let url = URL(string: urlString) else { return nil }
        if let hit = cache[urlString] { return hit }
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let image = UIImage(data: data) else { return nil }
        let size = CGSize(width: 120, height: 120)
        let scaled = UIGraphicsImageRenderer(size: size).image { _ in
            let ratio = min(size.width / image.size.width, size.height / image.size.height)
            let w = image.size.width * ratio, h = image.size.height * ratio
            image.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
        cache[urlString] = scaled
        return scaled
    }
}
