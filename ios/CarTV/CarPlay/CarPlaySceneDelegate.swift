import CarPlay
import Combine
import UIKit

/// CarPlay UI (audio app): favourites, recently played and channels by group.
/// Selecting a channel plays its audio and opens the Now Playing screen.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var cancellables: Set<AnyCancellable> = []
    private var store: PlaylistStore { PlaylistStore.shared }

    private let favoritesTab = CPListTemplate(title: "お気に入り", sections: [])
    private let recentTab = CPListTemplate(title: "最近", sections: [])
    private let channelsTab = CPListTemplate(title: "チャンネル", sections: [])

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        connect(interfaceController)
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        self.interfaceController = nil
        cancellables.removeAll()
    }

    private func connect(_ controller: CPInterfaceController) {
        interfaceController = controller
        favoritesTab.tabImage = UIImage(systemName: "star.fill")
        recentTab.tabImage = UIImage(systemName: "clock")
        channelsTab.tabImage = UIImage(systemName: "tv")
        favoritesTab.emptyViewTitleVariants = ["お気に入りはありません"]
        favoritesTab.emptyViewSubtitleVariants = ["iPhone の CarTV でチャンネルの ☆ をタップすると追加されます"]
        recentTab.emptyViewTitleVariants = ["最近再生したチャンネルはありません"]
        channelsTab.emptyViewTitleVariants = ["プレイリストがありません"]
        channelsTab.emptyViewSubtitleVariants = ["iPhone の CarTV でプレイリストを追加してください"]

        let tabs = CPTabBarTemplate(templates: [favoritesTab, recentTab, channelsTab])
        controller.setRootTemplate(tabs, animated: false, completion: nil)
        rebuild()

        // Keep CarPlay in sync with changes made on the phone.
        store.objectWillChange
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &cancellables)
    }

    private func rebuild() {
        let all = store.allChannels
        let favorites = store.favorites.compactMap { all[$0] }
        let recent = store.recent.compactMap { all[$0] }
        favoritesTab.updateSections([CPListSection(items: items(for: favorites))])
        recentTab.updateSections([CPListSection(items: items(for: recent))])
        channelsTab.updateSections(groupSections())
    }

    /// One row per group of the selected playlist; tapping opens that group's channels.
    private func groupSections() -> [CPListSection] {
        let playlists = store.playlists
        guard !playlists.isEmpty else { return [] }
        var sections: [CPListSection] = []
        for pl in playlists.prefix(CPListTemplate.maximumSectionCount) {
            let channels = store.channels(of: pl)
            var groups: [String] = []
            for c in channels where !groups.contains(c.group) { groups.append(c.group) }
            var rows: [CPListItem] = []
            let allRow = CPListItem(text: "すべて", detailText: "\(channels.count) チャンネル")
            allRow.accessoryType = .disclosureIndicator
            allRow.handler = { [weak self] _, done in
                self?.pushChannels(title: pl.name, channels); done()
            }
            rows.append(allRow)
            for g in groups.prefix(max(0, CPListTemplate.maximumItemCount - 1)) {
                let inGroup = channels.filter { $0.group == g }
                let row = CPListItem(text: g.isEmpty ? "その他" : g, detailText: "\(inGroup.count) チャンネル")
                row.accessoryType = .disclosureIndicator
                row.handler = { [weak self] _, done in
                    self?.pushChannels(title: g.isEmpty ? "その他" : g, inGroup); done()
                }
                rows.append(row)
            }
            sections.append(CPListSection(items: rows, header: pl.name, sectionIndexTitle: nil))
        }
        return sections
    }

    private func pushChannels(title: String, _ channels: [Channel]) {
        let template = CPListTemplate(title: title, sections: [CPListSection(items: items(for: channels))])
        interfaceController?.pushTemplate(template, animated: true, completion: nil)
    }

    private func items(for channels: [Channel]) -> [CPListItem] {
        let shown = Array(channels.prefix(CPListTemplate.maximumItemCount))
        let current = CarAudioPlayer.shared.current?.id
        return shown.enumerated().map { i, ch in
            let item = CPListItem(text: ch.name, detailText: ch.group.isEmpty ? nil : ch.group,
                                  image: UIImage(systemName: "tv"))
            item.isPlaying = ch.id == current
            item.handler = { [weak self] _, done in
                CarAudioPlayer.shared.play(shown, at: i)
                self?.showNowPlaying()
                done()
            }
            if !ch.logo.isEmpty {
                Task { if let img = await LogoCache.image(for: ch.logo) { item.setImage(img) } }
            }
            return item
        }
    }

    private func showNowPlaying() {
        guard let controller = interfaceController else { return }
        let nowPlaying = CPNowPlayingTemplate.shared
        if controller.topTemplate !== nowPlaying {
            controller.pushTemplate(nowPlaying, animated: true, completion: nil)
        }
        rebuild()
    }
}
