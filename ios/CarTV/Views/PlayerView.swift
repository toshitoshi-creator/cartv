import AVKit
import SwiftUI

/// Wraps AVPlayerViewController: native HLS, AirPlay to car head units / TVs, Picture in Picture.
struct AVPlayerControllerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.allowsPictureInPicturePlayback = true
        vc.canStartPictureInPictureAutomaticallyFromInline = true
        vc.entersFullScreenWhenPlaybackBegins = false
        vc.videoGravity = .resizeAspect
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        if vc.player !== player { vc.player = player }
    }
}

@MainActor
final class PlaybackModel: ObservableObject {
    let player = AVPlayer()
    @Published var list: [Channel]
    @Published var index: Int
    @Published var error: String?
    private var statusObservation: NSKeyValueObservation?

    init(list: [Channel], index: Int) {
        self.list = list
        self.index = index
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
    }

    var current: Channel { list[index] }

    func play(store: PlaylistStore?) {
        error = nil
        let ch = current
        guard let url = URL(string: ch.url) ?? URL(string: ch.url.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "") else {
            error = "URL が正しくありません"
            return
        }
        var headers: [String: String] = [:]
        if let ua = ch.userAgent { headers["User-Agent"] = ua }
        if let ref = ch.referrer { headers["Referer"] = ref }
        let asset = AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        statusObservation = item.observe(\.status) { [weak self] item, _ in
            Task { @MainActor in
                if item.status == .failed {
                    self?.error = "再生できませんでした: \(item.error?.localizedDescription ?? "不明なエラー")"
                }
            }
        }
        CarAudioPlayer.shared.stop()
        player.replaceCurrentItem(with: item)
        player.play()
        if !ch.id.isEmpty { store?.markPlayed(ch) }
    }

    func step(_ delta: Int, store: PlaylistStore?) {
        guard list.count > 1 else { return }
        index = (index + delta + list.count) % list.count
        play(store: store)
    }

    func stop() {
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}

struct PlayerScreen: View {
    @EnvironmentObject private var store: PlaylistStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: PlaybackModel

    init(list: [Channel], startIndex: Int) {
        _model = StateObject(wrappedValue: PlaybackModel(list: list, index: startIndex))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            AVPlayerControllerView(player: model.player).ignoresSafeArea()

            HStack(spacing: 12) {
                Button { model.stop(); dismiss() } label: { Image(systemName: "xmark") }
                Text(model.current.name).font(.headline).lineLimit(1)
                Spacer()
                if model.list.count > 1 {
                    Button { model.step(-1, store: store) } label: { Image(systemName: "backward.end.fill") }
                    Button { model.step(1, store: store) } label: { Image(systemName: "forward.end.fill") }
                }
                if !model.current.id.isEmpty {
                    Button { store.toggleFavorite(model.current) } label: {
                        Image(systemName: store.isFavorite(model.current) ? "star.fill" : "star")
                    }
                }
            }
            .font(.title3)
            .foregroundStyle(.white)
            .padding(.horizontal).padding(.vertical, 10)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.horizontal)
            .padding(.top, 4)

            if let error = model.error {
                VStack {
                    Spacer()
                    Text(error).padding().background(.red.opacity(0.8), in: RoundedRectangle(cornerRadius: 12)).padding(40)
                }
            }
        }
        .onAppear { model.play(store: store) }
        .onDisappear { model.stop() }
        .statusBarHidden()
    }
}
