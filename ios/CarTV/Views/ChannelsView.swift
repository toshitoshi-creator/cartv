import SwiftUI

struct PlayRequest: Identifiable {
    let id = UUID()
    let list: [Channel]
    let index: Int
}

struct ChannelsView: View {
    @EnvironmentObject private var ads: AdManager
    @EnvironmentObject private var store: PlaylistStore
    @State private var query = ""
    @State private var group = ChannelsView.all
    @State private var showAdd = false
    @State private var playRequest: PlayRequest?

    static let favorites = "★ お気に入り"
    static let recent = "最近"
    static let all = "すべて"

    private var playlistChannels: [Channel] { store.channels(of: store.selectedPlaylist) }

    private var groupNames: [String] {
        [Self.favorites, Self.recent, Self.all] + M3UParser.groups(playlistChannels)
    }

    private var visible: [Channel] {
        var list: [Channel]
        switch group {
        case Self.favorites:
            let all = store.allChannels
            list = store.favorites.compactMap { all[$0] }
        case Self.recent:
            let all = store.allChannels
            list = store.recent.compactMap { all[$0] }
        case Self.all:
            list = playlistChannels
        default:
            list = playlistChannels.filter { $0.group == group }
        }
        let q = query.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            list = list.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.group.localizedCaseInsensitiveContains(q) }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.playlists.isEmpty {
                    emptyState
                } else {
                    content
                }
            }
            .navigationTitle(store.selectedPlaylist?.name ?? "テレビ")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if store.playlists.count > 1 {
                        Menu {
                            Picker("プレイリスト", selection: $store.selectedPlaylistID) {
                                ForEach(store.playlists) { Text($0.name).tag(Optional($0.id)) }
                            }
                        } label: { Label("切替", systemImage: "list.bullet") }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showAdd = true } label: { Label("追加", systemImage: "plus") }
                }
            }
            .searchable(text: $query, prompt: "チャンネル検索")
            .sheet(isPresented: $showAdd) { AddPlaylistView() }
            .fullScreenCover(item: $playRequest, onDismiss: { ads.adBreak() }) { req in
                PlayerScreen(list: req.list, startIndex: req.index)
            }
            .onChange(of: store.selectedPlaylistID) { _ in group = Self.all }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(groupNames, id: \.self) { name in
                        Button(name) { group = name }
                            .font(.subheadline.weight(group == name ? .bold : .regular))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(group == name ? Color.primary : Color(.secondarySystemBackground), in: Capsule())
                            .foregroundStyle(group == name ? Color(.systemBackground) : Color.primary)
                    }
                }
                .padding(.horizontal).padding(.vertical, 8)
            }
            ScrollView {
                let list = visible
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(Array(list.enumerated()), id: \.offset) { i, ch in
                        ChannelCard(channel: ch, isFavorite: store.isFavorite(ch))
                            .onTapGesture { playRequest = PlayRequest(list: list, index: i) }
                            .contextMenu {
                                Button { store.toggleFavorite(ch) } label: {
                                    Label(store.isFavorite(ch) ? "お気に入りから削除" : "お気に入りに追加",
                                          systemImage: store.isFavorite(ch) ? "star.slash" : "star")
                                }
                                Button(action: { UIPasteboard.general.string = ch.url }) { Label("URLをコピー", systemImage: "doc.on.doc") }
                            }
                    }
                }
                .padding()
                if list.isEmpty {
                    Text("該当するチャンネルがありません").foregroundStyle(.secondary).padding(.top, 40)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "tv").font(.system(size: 56)).foregroundStyle(.secondary)
            Text("プレイリストがありません").font(.title3.bold())
            Text("M3U / M3U8 の URL・ファイルを追加してください。").foregroundStyle(.secondary)
            Button { showAdd = true } label: { Label("プレイリストを追加", systemImage: "plus") }
                .buttonStyle(.borderedProminent)
            Button("デモプレイリストを読み込む") {
                try? store.add(name: "デモ", url: nil, text: DemoPlaylist.text)
            }
        }
        .padding()
    }
}

struct ChannelCard: View {
    let channel: Channel
    let isFavorite: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Color(.tertiarySystemBackground))
                if let url = URL(string: channel.logo), !channel.logo.isEmpty {
                    AsyncImage(url: url) { img in
                        img.resizable().scaledToFit().padding(8)
                    } placeholder: { initials }
                } else {
                    initials
                }
            }
            .frame(height: 72)
            Text(channel.name).font(.headline).lineLimit(2)
            Text(channel.group).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topTrailing) {
            if isFavorite { Image(systemName: "star.fill").foregroundStyle(.yellow).padding(8) }
        }
        .contentShape(Rectangle())
    }

    private var initials: some View {
        Text(String(channel.name.filter { $0.isLetter || $0.isNumber }.prefix(2)).uppercased())
            .font(.title.bold()).foregroundStyle(.secondary)
    }
}

enum DemoPlaylist {
    static let text = """
    #EXTM3U
    #EXTINF:-1 group-title="デモ",Apple HLS テスト (fMP4)
    https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
    #EXTINF:-1 group-title="デモ",Apple HLS テスト (TS)
    https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8
    #EXTINF:-1 group-title="デモ",Mux テストストリーム
    https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8
    #EXTINF:-1 group-title="映画",Big Buck Bunny (MP4)
    https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4
    #EXTINF:-1 group-title="映画",Sintel (MP4)
    https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4
    """
}
