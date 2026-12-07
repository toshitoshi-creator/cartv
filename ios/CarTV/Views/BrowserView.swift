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

    // Open target=_blank links in the same view.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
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
