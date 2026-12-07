import SwiftUI

struct ContentView: View {
    @AppStorage("selectedTab") private var tab = 0
    @AppStorage("drivingWarningAccepted") private var warningAccepted = false
    @EnvironmentObject private var ads: AdManager

    var body: some View {
        TabView(selection: $tab) {
            ChannelsView()
                .tabItem { Label("テレビ", systemImage: "tv") }
                .tag(0)
            VideoView()
                .tabItem { Label("動画", systemImage: "play.rectangle") }
                .tag(1)
            BrowserView()
                .tabItem { Label("ブラウザ", systemImage: "globe") }
                .tag(2)
            MirrorView()
                .tabItem { Label("ミラー", systemImage: "rectangle.on.rectangle") }
                .tag(3)
            SettingsView()
                .tabItem { Label("設定", systemImage: "gearshape") }
                .tag(4)
        }
        .onChange(of: tab) { _ in ads.adBreak() }
        .alert("安全運転のお願い", isPresented: .constant(!warningAccepted)) {
            Button("同意する") { warningAccepted = true }
        } message: {
            Text("運転中は映像を注視したり操作したりしないでください。動画の視聴・ブラウザの操作は安全な場所に停車してから行ってください。")
        }
    }
}
