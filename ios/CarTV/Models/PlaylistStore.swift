import Foundation
import SwiftUI

struct Playlist: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var url: String?
    var text: String
    var updatedAt: Date = Date()

    var channels: [Channel] { M3UParser.parse(text).channels }
}

@MainActor
final class PlaylistStore: ObservableObject {
    /// Shared by the phone UI and the CarPlay scene.
    static let shared = PlaylistStore()

    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var channelsByPlaylist: [UUID: [Channel]] = [:]
    @Published var selectedPlaylistID: UUID? {
        didSet { UserDefaults.standard.set(selectedPlaylistID?.uuidString, forKey: "selectedPlaylist") }
    }
    @Published private(set) var favorites: [String] = UserDefaults.standard.stringArray(forKey: "favorites") ?? []
    @Published private(set) var recent: [String] = UserDefaults.standard.stringArray(forKey: "recent") ?? []
    @Published private(set) var videoHistory: [String] = UserDefaults.standard.stringArray(forKey: "videoHistory") ?? []

    private let fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("playlists.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([Playlist].self, from: data) {
            playlists = decoded
            reindex()
        }
        if let s = UserDefaults.standard.string(forKey: "selectedPlaylist"), let id = UUID(uuidString: s) {
            selectedPlaylistID = id
        }
        if selectedPlaylistID == nil || !playlists.contains(where: { $0.id == selectedPlaylistID }) {
            selectedPlaylistID = playlists.first?.id
        }
    }

    var selectedPlaylist: Playlist? { playlists.first { $0.id == selectedPlaylistID } }

    func channels(of playlist: Playlist?) -> [Channel] {
        guard let playlist else { return [] }
        return channelsByPlaylist[playlist.id] ?? []
    }

    var allChannels: [String: Channel] {
        var map: [String: Channel] = [:]
        for list in channelsByPlaylist.values { for c in list { map[c.id] = c } }
        return map
    }

    // MARK: Playlists

    func add(name: String, url: String?, text: String) throws {
        let parsed = M3UParser.parse(text)
        guard !parsed.channels.isEmpty else { throw StoreError.noChannels }
        let pl = Playlist(name: name.isEmpty ? "プレイリスト" : name, url: url, text: text)
        playlists.append(pl)
        channelsByPlaylist[pl.id] = parsed.channels
        selectedPlaylistID = pl.id
        save()
    }

    func add(name: String, url: String) async throws {
        guard let u = URL(string: url) else { throw StoreError.badURL }
        let text = try await Self.download(u)
        let fallback = u.deletingPathExtension().lastPathComponent
        try add(name: name.isEmpty ? fallback : name, url: url, text: text)
    }

    func refresh(_ playlist: Playlist) async throws {
        guard let s = playlist.url, let u = URL(string: s), let i = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        let text = try await Self.download(u)
        playlists[i].text = text
        playlists[i].updatedAt = Date()
        channelsByPlaylist[playlist.id] = M3UParser.parse(text).channels
        save()
    }

    func remove(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id }
        channelsByPlaylist[playlist.id] = nil
        if selectedPlaylistID == playlist.id { selectedPlaylistID = playlists.first?.id }
        save()
    }

    func removeAll() {
        playlists = []
        channelsByPlaylist = [:]
        favorites = []
        recent = []
        videoHistory = []
        selectedPlaylistID = nil
        for key in ["favorites", "recent", "videoHistory"] { UserDefaults.standard.removeObject(forKey: key) }
        save()
    }

    static func download(_ url: URL) async throws -> String {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        req.setValue("CarTV/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw StoreError.http(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw StoreError.noChannels
        }
        return text
    }

    // MARK: Favorites / history

    func isFavorite(_ c: Channel) -> Bool { favorites.contains(c.id) }

    func toggleFavorite(_ c: Channel) {
        if let i = favorites.firstIndex(of: c.id) { favorites.remove(at: i) } else { favorites.append(c.id) }
        UserDefaults.standard.set(favorites, forKey: "favorites")
    }

    func markPlayed(_ c: Channel) {
        recent = Array(([c.id] + recent.filter { $0 != c.id }).prefix(30))
        UserDefaults.standard.set(recent, forKey: "recent")
    }

    func addVideoHistory(_ url: String) {
        videoHistory = Array(([url] + videoHistory.filter { $0 != url }).prefix(20))
        UserDefaults.standard.set(videoHistory, forKey: "videoHistory")
    }

    func removeVideoHistory(_ url: String) {
        videoHistory.removeAll { $0 == url }
        UserDefaults.standard.set(videoHistory, forKey: "videoHistory")
    }

    // MARK: Persistence

    private func reindex() {
        channelsByPlaylist = Dictionary(uniqueKeysWithValues: playlists.map { ($0.id, $0.channels) })
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(playlists)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to save playlists: \(error)")
        }
    }

    /// JSON served to the car display web app at /api/playlists.
    func exportJSON() -> Data {
        let items = playlists.map { ["id": $0.id.uuidString, "name": $0.name, "url": $0.url ?? "", "text": $0.text] }
        return (try? JSONSerialization.data(withJSONObject: items)) ?? Data("[]".utf8)
    }

    enum StoreError: LocalizedError {
        case noChannels, badURL, http(Int)
        var errorDescription: String? {
            switch self {
            case .noChannels: return "チャンネルが見つかりませんでした"
            case .badURL: return "URL が正しくありません"
            case .http(let code): return "取得に失敗しました (HTTP \(code))"
            }
        }
    }
}
