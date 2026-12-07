import SwiftUI
import UniformTypeIdentifiers

struct VideoView: View {
    @EnvironmentObject private var ads: AdManager
    @EnvironmentObject private var store: PlaylistStore
    @State private var url = ""
    @State private var importing = false
    @State private var playRequest: PlayRequest?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("動画URL (mp4 / m3u8 / mov)", text: $url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onSubmit(playURL)
                    HStack {
                        Button("再生", action: playURL).buttonStyle(.borderedProminent)
                        Button("貼り付け") { url = UIPasteboard.general.string ?? "" }.buttonStyle(.bordered)
                        Spacer()
                        Button { importing = true } label: { Label("ファイル", systemImage: "folder") }.buttonStyle(.bordered)
                    }
                }
                if let message { Section { Text(message).foregroundStyle(.secondary) } }
                Section("最近再生した動画") {
                    if store.videoHistory.isEmpty {
                        Text("履歴はまだありません").foregroundStyle(.secondary)
                    }
                    ForEach(store.videoHistory, id: \.self) { item in
                        Button { open(item) } label: {
                            Label(item, systemImage: "play.circle").lineLimit(1)
                        }
                    }
                    .onDelete { idx in idx.map { store.videoHistory[$0] }.forEach(store.removeVideoHistory) }
                }
            }
            .navigationTitle("動画")
            .fullScreenCover(item: $playRequest, onDismiss: { ads.adBreak() }) { req in PlayerScreen(list: req.list, startIndex: req.index) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.movie, .audiovisualContent, .audio]) { result in
                guard case .success(let file) = result else { return }
                playLocal(file)
            }
        }
    }

    private func playURL() {
        let s = url.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return }
        if s.lowercased().hasSuffix(".m3u") {
            Task {
                do {
                    try await store.add(name: "", url: s)
                    message = "プレイリストとして追加しました(テレビタブ)"
                } catch { message = error.localizedDescription }
            }
            return
        }
        open(s)
    }

    private func open(_ s: String) {
        store.addVideoHistory(s)
        let ch = Channel(id: "", name: URL(string: s)?.lastPathComponent ?? s, url: s, logo: "", group: "", tvgId: "", duration: -1)
        playRequest = PlayRequest(list: [ch], index: 0)
    }

    /// Copies a picked file into tmp so it stays readable after the security scope ends.
    private func playLocal(_ file: URL) {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(file.lastPathComponent)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.copyItem(at: file, to: dest)
            let ch = Channel(id: "", name: file.lastPathComponent, url: dest.absoluteString, logo: "", group: "", tvgId: "", duration: -1)
            playRequest = PlayRequest(list: [ch], index: 0)
        } catch {
            message = "ファイルを開けませんでした: \(error.localizedDescription)"
        }
    }
}
