import AVFoundation
import SwiftUI

@main
struct CarTVApp: App {
    @StateObject private var store = PlaylistStore.shared
    @StateObject private var server = LocalWebServer()
    @StateObject private var pro = ProStore()
    @StateObject private var ads = AdManager()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("serveToCar") private var serveToCar = true
    @AppStorage("drivingWarningAccepted") private var warningAccepted = false

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(server)
                .environmentObject(pro)
                .environmentObject(ads)
                .preferredColorScheme(.dark)
                .tint(Color("AccentColor"))
                .onAppear {
                    server.playlistsJSON = { [store] in store.exportJSON() }
                    if serveToCar { server.start() }
                    ads.isPro = pro.isPro
                    ads.setActive(true)
                    startAds()
                }
                .onChange(of: pro.isPro) { isPro in
                    ads.isPro = isPro
                    startAds()
                }
                .onChange(of: warningAccepted) { _ in startAds() }
                .onChange(of: serveToCar) { on in on ? server.start() : server.stop() }
                .onChange(of: scenePhase) { phase in
                    if phase == .active, serveToCar { server.start() }
                    ads.setActive(phase == .active)
                    if phase == .active { startAds() }
                }
                .onOpenURL { url in importPlaylistFile(url) }
        }
    }

    /// Consent / tracking prompts need the app active and no other alert on screen.
    private func startAds() {
        guard warningAccepted, !pro.isPro, scenePhase == .active else { return }
        Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            await ads.start()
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
