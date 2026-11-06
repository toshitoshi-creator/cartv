import ReplayKit
import SwiftUI

/// System broadcast picker that starts the CarTV broadcast upload extension.
struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        picker.preferredExtension = (Bundle.main.bundleIdentifier ?? "") + ".Broadcast"
        picker.showsMicrophoneButton = false
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}

struct MirrorView: View {
    @EnvironmentObject private var server: LocalWebServer
    @State private var addresses: [NetworkInfo.Address] = []
    @State private var isBroadcasting = UIScreen.main.isCaptured

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 16) {
                        ZStack {
                            Circle().fill(isBroadcasting ? Color.red.opacity(0.2) : Color(.tertiarySystemBackground)).frame(width: 96, height: 96)
                            BroadcastPicker().frame(width: 64, height: 64)
                        }
                        Text(isBroadcasting ? "ミラーリング中" : "ボタンを押して「ブロードキャストを開始」")
                            .font(.headline)
                            .foregroundStyle(isBroadcasting ? .red : .primary)
                        Text("スマホの画面全体をリアルタイムで車載ディスプレイのブラウザに表示します。")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical)
                }

                Section("車載ブラウザで開くアドレス") {
                    if addresses.isEmpty {
                        Text("ネットワークが見つかりません。インターネット共有をオンにするか Wi‑Fi に接続してください。")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(addresses) { a in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(a.label).font(.caption).foregroundStyle(.secondary)
                            Text("http://\(a.ip):\(String(LocalWebServer.defaultPort))")
                                .font(.title3.monospaced().bold()).textSelection(.enabled)
                            Text("ミラー映像のみ: http://\(a.ip):8081/stream.mjpg")
                                .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        .padding(.vertical, 4)
                    }
                    HStack {
                        Circle().fill(server.isRunning ? .green : .gray).frame(width: 10, height: 10)
                        Text(server.isRunning ? "車載用Webアプリ配信中" : "配信停止中(設定でオン)").font(.footnote)
                        if let err = server.lastError { Text(err).font(.footnote).foregroundStyle(.red) }
                    }
                }

                Section("使い方") {
                    Label("iPhone の「インターネット共有」をオンにし、車載ディスプレイ(カーナビ/Android ボックス等)を Wi‑Fi 接続します。", systemImage: "1.circle")
                    Label("上のボタンからブロードキャストを開始します。", systemImage: "2.circle")
                    Label("車のブラウザで上のアドレスを開き「ミラー」タブで接続します。", systemImage: "3.circle")
                    Label("AirPlay 対応のディスプレイなら、コントロールセンターの「画面ミラーリング」も使えます。", systemImage: "airplayvideo")
                }
                .font(.subheadline)
            }
            .navigationTitle("ミラーリング")
            .refreshable { addresses = NetworkInfo.ipv4Addresses() }
            .onAppear { addresses = NetworkInfo.ipv4Addresses() }
            .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
                isBroadcasting = UIScreen.main.isCaptured
                addresses = NetworkInfo.ipv4Addresses()
            }
        }
    }
}
