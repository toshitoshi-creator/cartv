import SwiftUI
import UniformTypeIdentifiers

struct AddPlaylistView: View {
    @EnvironmentObject private var store: PlaylistStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var url = ""
    @State private var text = ""
    @State private var importing = false
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("名前") {
                    TextField("マイプレイリスト", text: $name)
                }
                Section("URL から") {
                    TextField("https://example.com/playlist.m3u", text: $url)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("クリップボードから貼り付け") { url = UIPasteboard.general.string ?? "" }
                }
                Section("ファイル / テキストから") {
                    Button { importing = true } label: { Label("ファイルを選択", systemImage: "folder") }
                    TextEditor(text: $text).frame(minHeight: 100).font(.footnote.monospaced())
                }
                if let error {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("プレイリストを追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if loading { ProgressView() } else { Button("読み込む", action: submit).bold() }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: Self.playlistTypes) { result in
                guard case .success(let file) = result else { return }
                let scoped = file.startAccessingSecurityScopedResource()
                defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                if let content = try? String(contentsOf: file) {
                    text = content
                    if name.isEmpty { name = file.deletingPathExtension().lastPathComponent }
                } else {
                    error = "ファイルを読み込めませんでした"
                }
            }
        }
    }

    static var playlistTypes: [UTType] {
        [UTType("public.m3u-playlist"), UTType("public.m3u8-playlist"), .plainText, .data].compactMap { $0 }
    }

    private func submit() {
        error = nil
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = url.trimmingCharacters(in: .whitespaces)
        if !trimmedText.isEmpty {
            do {
                try store.add(name: name, url: nil, text: trimmedText)
                dismiss()
            } catch { self.error = error.localizedDescription }
            return
        }
        guard !trimmedURL.isEmpty else { error = "URL・ファイル・テキストのいずれかを指定してください"; return }
        loading = true
        Task {
            defer { loading = false }
            do {
                try await store.add(name: name, url: trimmedURL)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
