import SwiftUI
import WebKit

@MainActor
final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    let webView: WKWebView
    @Published var address = ""
    @Published var title = ""
    @Published var progress: Double = 0
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var showingHome = true
    @Published private(set) var adBlockActive = false
    private var adBlockOn = false
    private var observations: [NSKeyValueObservation] = []

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: config)
        webView.allowsBackForwardNavigationGestures = true
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
        observations = [
            webView.observe(\.estimatedProgress) { [weak self] wv, _ in Task { @MainActor in self?.progress = wv.estimatedProgress } },
            webView.observe(\.url) { [weak self] wv, _ in Task { @MainActor in self?.address = wv.url?.absoluteString ?? "" } },
            webView.observe(\.title) { [weak self] wv, _ in Task { @MainActor in self?.title = wv.title ?? "" } },
            webView.observe(\.canGoBack) { [weak self] wv, _ in Task { @MainActor in self?.canGoBack = wv.canGoBack } },
            webView.observe(\.canGoForward) { [weak self] wv, _ in Task { @MainActor in self?.canGoForward = wv.canGoForward } },
        ]
    }

    func load(_ input: String) {
        guard let url = Self.normalize(input) else { return }
        showingHome = false
        webView.load(URLRequest(url: url))
    }

    static func normalize(_ input: String) -> URL? {
        let s = input.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        if s.lowercased().hasPrefix("http://") || s.lowercased().hasPrefix("https://") { return URL(string: s) }
        if s.range(of: #"^[\w-]+(\.[\w-]+)+(:\d+)?(/.*)?$"#, options: .regularExpression) != nil {
            return URL(string: "https://" + s)
        }
        var comps = URLComponents(string: "https://www.google.com/search")!
        comps.queryItems = [URLQueryItem(name: "q", value: s)]
        return comps.url
    }

    /// Turns the ad blocker on/off. Reloads the current page when the state changes.
    func setAdBlock(_ on: Bool) async {
        adBlockOn = on
        let controller = webView.configuration.userContentController
        controller.removeAllContentRuleLists()
        if on, let list = await AdBlocker.ruleList() {
            controller.add(list)
            adBlockActive = true
        } else {
            adBlockActive = false
        }
        if !showingHome, webView.url != nil { webView.reload() }
    }

    // Open target=_blank links in the same view. With the ad blocker on,
    // only windows opened by a user tap are allowed (blocks pop-up ads).
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard navigationAction.targetFrame == nil else { return nil }
        if adBlockOn && navigationAction.navigationType != .linkActivated { return nil }
        webView.load(navigationAction.request)
        return nil
    }
}

/// Builds a WebKit content blocker (WKContentRuleList) from a built-in list of
/// ad / tracking domains and common ad element selectors.
enum AdBlocker {
    static let identifier = "CarTVAdBlock-v1"   // bump when the rules change

    static let domains = [
        // Global ad networks
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google.com",
        "adservice.google.co.jp", "googletagservices.com", "amazon-adsystem.com", "adnxs.com",
        "criteo.com", "criteo.net", "taboola.com", "outbrain.com", "rubiconproject.com", "pubmatic.com",
        "openx.net", "casalemedia.com", "indexww.com", "advertising.com", "adsrvr.org", "moatads.com",
        "smartadserver.com", "yieldmo.com", "teads.tv", "33across.com", "sharethrough.com",
        "triplelift.com", "bidswitch.net", "adform.net", "media.net", "mgid.com", "revcontent.com",
        "zedo.com", "popads.net", "popcash.net", "propellerads.com", "exoclick.com", "juicyads.com",
        "adsterra.com", "trafficjunky.net", "onclickads.net", "scorecardresearch.com", "quantserve.com",
        // Japanese ad networks
        "i-mobile.co.jp", "microad.jp", "microad.net", "impact-ad.jp", "adingo.jp", "fluct.jp",
        "gmossp-sp.jp", "logly.co.jp", "popin.cc", "nend.net", "ad-stir.com", "socdm.com",
        "yads.yahoo.co.jp", "yads.c.yimg.jp", "adtdp.com", "genieesspv.jp", "gsspat.jp", "uncn.jp",
        "adlantis.jp", "ad-m.asia", "zucks.net", "fout.jp", "adjust-net.jp", "amoad.com",
    ]

    static let hiddenSelectors = [
        "ins.adsbygoogle", ".adsbygoogle", "[id^='google_ads_']", "[id^='div-gpt-ad']",
        "iframe[src*='doubleclick.net']", "iframe[src*='googlesyndication.com']",
        ".trc_rbox_container", ".OUTBRAIN", "[id^='taboola-']", ".yads_ad", ".yadsOverlay",
    ]

    static func rulesJSON() -> String {
        var rules: [[String: Any]] = domains.map { d in
            let escaped = d.replacingOccurrences(of: ".", with: "\\.")
            return ["trigger": ["url-filter": "^[^:]+://+([^:/]+\\.)?\(escaped)[/:]"],
                    "action": ["type": "block"]]
        }
        rules.append(["trigger": ["url-filter": ".*"],
                      "action": ["type": "css-display-none", "selector": hiddenSelectors.joined(separator: ", ")]])
        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    private static var cached: WKContentRuleList?

    @MainActor
    static func ruleList() async -> WKContentRuleList? {
        if let cached { return cached }
        guard let store = WKContentRuleListStore.default() else { return nil }
        let existing: WKContentRuleList? = await withCheckedContinuation { cont in
            store.lookUpContentRuleList(forIdentifier: identifier) { list, _ in cont.resume(returning: list) }
        }
        if let existing {
            cached = existing
            return existing
        }
        let compiled: WKContentRuleList? = await withCheckedContinuation { cont in
            store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: rulesJSON()) { list, error in
                if let error { print("AdBlocker compile failed: \(error)") }
                cont.resume(returning: list)
            }
        }
        cached = compiled
        return compiled
    }
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct Bookmark: Identifiable, Codable, Hashable {
    var id: String { url }
    var name: String
    var url: String
}

struct BrowserView: View {
    @StateObject private var model = BrowserModel()
    @AppStorage("bookmarks") private var bookmarksData: Data = (try? JSONEncoder().encode(BrowserView.defaultBookmarks)) ?? Data()
    @AppStorage("adBlockEnabled") private var adBlockEnabled = true
    @EnvironmentObject private var pro: ProStore
    /// Ad blocking is a Pro feature.
    private var adBlockOn: Bool { adBlockEnabled && pro.isPro }
    @FocusState private var addressFocused: Bool

    static let defaultBookmarks = [
        Bookmark(name: "Google", url: "https://www.google.com"),
        Bookmark(name: "YouTube", url: "https://m.youtube.com"),
        Bookmark(name: "Wikipedia", url: "https://ja.m.wikipedia.org"),
        Bookmark(name: "Yahoo! JAPAN", url: "https://www.yahoo.co.jp"),
    ]

    private var bookmarks: [Bookmark] {
        (try? JSONDecoder().decode([Bookmark].self, from: bookmarksData)) ?? Self.defaultBookmarks
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { model.webView.goBack() } label: { Image(systemName: "chevron.left") }.disabled(!model.canGoBack)
                Button { model.webView.goForward() } label: { Image(systemName: "chevron.right") }.disabled(!model.canGoForward)
                TextField("URL または検索", text: $model.address)
                    .keyboardType(.webSearch).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($addressFocused)
                    .onSubmit { model.load(model.address) }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                Button {
                    if model.showingHome { model.load(model.address) } else { model.webView.reload() }
                } label: { Image(systemName: "arrow.clockwise") }
                Menu {
                    Button(action: { model.showingHome = true }) { Label("ホーム", systemImage: "house") }
                    Button(action: { addBookmark() }) { Label("ブックマークに追加", systemImage: "bookmark") }.disabled(model.webView.url == nil)
                    if let url = model.webView.url {
                        ShareLink(item: url) { Label("共有", systemImage: "square.and.arrow.up") }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
            .font(.title3)
            .padding(.horizontal).padding(.vertical, 8)

            if model.progress > 0 && model.progress < 1 {
                ProgressView(value: model.progress).progressViewStyle(.linear)
            }

            ZStack {
                WebViewContainer(webView: model.webView)
                if model.showingHome { home }
            }
        }
        .task { await model.setAdBlock(adBlockOn) }
        .onChange(of: adBlockOn) { on in Task { await model.setAdBlock(on) } }
    }

    private var home: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 16)], spacing: 16) {
                ForEach(bookmarks) { bm in
                    Button { model.load(bm.url) } label: {
                        VStack(spacing: 8) {
                            Text(String(bm.name.prefix(1)))
                                .font(.title.bold()).foregroundStyle(.white)
                                .frame(width: 56, height: 56)
                                .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 14))
                            Text(bm.name).font(.subheadline).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive, action: { removeBookmark(bm) }) { Label("削除", systemImage: "trash") }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemBackground))
    }

    private func addBookmark() {
        guard let url = model.webView.url?.absoluteString else { return }
        var list = bookmarks.filter { $0.url != url }
        list.append(Bookmark(name: model.title.isEmpty ? url : model.title, url: url))
        bookmarksData = (try? JSONEncoder().encode(list)) ?? bookmarksData
    }

    private func removeBookmark(_ bm: Bookmark) {
        bookmarksData = (try? JSONEncoder().encode(bookmarks.filter { $0 != bm })) ?? bookmarksData
    }
}
