import AVFoundation
import SwiftUI

@main
struct CarTVApp: App {
    @StateObject private var store = PlaylistStore()
    @StateObject private var server = LocalWebServer()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("serveToCar") private var serveToCar = true

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(server)
                .preferredColorScheme(.dark)
                .tint(Color("AccentColor"))
                .onAppear {
                    server.playlistsJSON = { [store] in store.exportJSON() }
                    if serveToCar { server.start() }
                }
                .onChange(of: serveToCar) { on in on ? server.start() : server.stop() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active, serveToCar { server.start() }
                }
                .onOpenURL { url in importPlaylistFile(url) }
        }
    }

    /// Handles .m3u / .m3u8 files opened from Files, AirDrop or other apps.
    private func importPlaylistFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url) else { return }
        try? store.add(name: url.deletingPathExtension().lastPathComponent, url: nil, text: text)
    }
}
