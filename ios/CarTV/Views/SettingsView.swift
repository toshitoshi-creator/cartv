import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: PlaylistStore
    @AppStorage("serveToCar") private var serveToCar = true
    @AppStorage("adBlockEnabled") private var adBlockEnabled = true
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var ads: AdManager
    @State private var showPro = false
    @State private var showAdd = false
    @State private var confirmReset = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("プレイリスト") {
                    ForEach(store.playlists) { pl in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pl.name)
                            Text("\(store.channels(of: pl).count) チャンネル・\(pl.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                            if let url = pl.url { Text(url).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        .swipeActions {
                            Button("削除", role: .destructive) { store.remove(pl) }
                            if pl.url != nil {
                                Button("更新") { refresh(pl) }.tint(.blue)
                            }
                        }
                    }
                    Button { showAdd = true } label: { Label("プレイリストを追加", systemImage: "plus") }
                }

                Section {
                    Button { showPro = true } label: {
                        HStack {
                            Label("CarTV Pro", systemImage: "crown.fill")
                            Spacer()
                            Text(pro.isPro ? "利用中" : "広告を非表示にする").foregroundStyle(.secondary)
                        }
                    }
                    if !pro.isPro {
                        Button { Task { await pro.redeemOfferCode() } } label: {
                            Label("コードを入力", systemImage: "ticket")
                        }
                    }
                    Toggle(isOn: Binding(
                        get: { pro.isPro && adBlockEnabled },
                        set: { on in if pro.isPro { adBlockEnabled = on } else { showPro = true } }
                    )) {
                        Label("ブラウザの広告ブロック", systemImage: "hand.raised")
                    }
                } header: {
                    Text("Pro")
                } footer: {
                    Text(pro.isPro
                         ? "広告ブロックをオンにすると、ブラウザで広告やポップアップを表示しません。ページが正しく表示されない場合はオフにしてください。"
                         : "Pro プランに登録すると、アプリ内の広告が表示されなくなり、ブラウザの広告ブロックも使えます。")
                }

                Section {
                    Toggle("車載ブラウザ向けに配信 (ポート 8080)", isOn: $serveToCar)
                } header: {
                    Text("車載ディスプレイ連携")
                } footer: {
                    Text("オンにすると、同じネットワーク上の車載ブラウザから CarTV の画面を開いてプレイリストを同期できます。アプリがフォアグラウンドの間のみ動作します。")
                }

                Section("このアプリについて") {
                    Link(destination: Legal.privacyURL) { Label("プライバシーポリシー", systemImage: "hand.raised.square") }
                    Link(destination: Legal.termsURL) { Label("利用規約", systemImage: "doc.text") }
                    if ads.privacyOptionsRequired && !pro.isPro {
                        Button { Task { await ads.showPrivacyOptions() } } label: {
                            Label("広告のプライバシー設定", systemImage: "slider.horizontal.3")
                        }
                    }
                }

                if let message { Section { Text(message) } }

                Section {
                    Button("すべてのデータを削除", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("CarTV はメディアプレイヤーです。コンテンツは含まれていません。視聴権のあるストリームのみ再生してください。運転中の操作・注視はおやめください。")
                }
            }
            .navigationTitle("設定")
            .sheet(isPresented: $showAdd) { AddPlaylistView() }
            .sheet(isPresented: $showPro) { ProView() }
            .confirmationDialog("プレイリスト・お気に入り・履歴をすべて削除しますか?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("削除", role: .destructive) { store.removeAll() }
            }
        }
    }

    private func refresh(_ pl: Playlist) {
        Task {
            do {
                try await store.refresh(pl)
                message = "\(pl.name) を更新しました"
            } catch {
                message = "更新に失敗しました: \(error.localizedDescription)"
            }
        }
    }
}
