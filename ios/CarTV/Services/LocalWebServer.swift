import Foundation
import Network

/// Minimal HTTP/1.1 server that serves the bundled car-display web app (the `web` folder)
/// plus `/api/playlists`, so a car's built‑in browser can open `http://<iPhone IP>:8080/`.
final class LocalWebServer: ObservableObject {
    static let defaultPort: UInt16 = 8080

    @Published private(set) var isRunning = false
    @Published private(set) var lastError: String?

    let port: UInt16
    /// Returns the JSON body for /api/playlists. Called on the main thread.
    var playlistsJSON: @MainActor () -> Data = { Data("[]".utf8) }

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "cartv.webserver")
    private let webRoot: URL? = Bundle.main.url(forResource: "web", withExtension: nil)

    init(port: UInt16 = LocalWebServer.defaultPort) {
        self.port = port
    }

    func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
            l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
            l.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready: self?.isRunning = true; self?.lastError = nil
                    case .failed(let e): self?.isRunning = false; self?.lastError = e.localizedDescription; self?.listener = nil
                    case .cancelled: self?.isRunning = false
                    default: break
                    }
                }
            }
            l.start(queue: queue)
            listener = l
        } catch {
            lastError = error.localizedDescription
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: - Connections

    private func accept(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveRequest(conn, buffer: Data())
    }

    private func receiveRequest(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let range = buf.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buf[..<range.lowerBound], as: UTF8.self)
                self.route(head: head, conn: conn)
            } else if error != nil || isComplete || buf.count > 64 * 1024 {
                conn.cancel()
            } else {
                self.receiveRequest(conn, buffer: buf)
            }
        }
    }

    private func route(head: String, conn: NWConnection) {
        let requestLine = head.components(separatedBy: "\r\n").first ?? ""
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return send(conn, status: 400, type: "text/plain", body: Data("Bad Request".utf8)) }
        let method = String(parts[0])
        var path = String(parts[1]).components(separatedBy: "?").first ?? "/"
        path = path.removingPercentEncoding ?? path

        if method == "OPTIONS" { return send(conn, status: 204, type: "text/plain", body: Data()) }
        guard method == "GET" || method == "HEAD" else {
            return send(conn, status: 405, type: "text/plain", body: Data("Method Not Allowed".utf8))
        }

        if path == "/api/playlists" {
            Task { @MainActor in
                let body = self.playlistsJSON()
                self.queue.async { self.send(conn, status: 200, type: "application/json; charset=utf-8", body: body) }
            }
            return
        }
        if path == "/api/ping" {
            return send(conn, status: 200, type: "application/json", body: Data(#"{"app":"CarTV","ok":true}"#.utf8))
        }

        serveFile(path: path, conn: conn, headOnly: method == "HEAD")
    }

    private func serveFile(path: String, conn: NWConnection, headOnly: Bool) {
        guard let root = webRoot?.standardizedFileURL else {
            return send(conn, status: 500, type: "text/plain", body: Data("web bundle missing".utf8))
        }
        var rel = path
        if rel.hasSuffix("/") { rel += "index.html" }
        let file = root.appendingPathComponent(String(rel.drop(while: { $0 == "/" }))).standardizedFileURL
        guard file.path.hasPrefix(root.path), let data = try? Data(contentsOf: file) else {
            return send(conn, status: 404, type: "text/plain", body: Data("Not Found".utf8))
        }
        send(conn, status: 200, type: Self.mimeType(for: file.pathExtension), body: headOnly ? Data() : data, contentLength: data.count)
    }

    private func send(_ conn: NWConnection, status: Int, type: String, body: Data, contentLength: Int? = nil) {
        let reason = [200: "OK", 204: "No Content", 400: "Bad Request", 404: "Not Found", 405: "Method Not Allowed", 500: "Internal Server Error"][status] ?? "OK"
        var header = "HTTP/1.1 \(status) \(reason)\r\n"
        header += "Content-Type: \(type)\r\n"
        header += "Content-Length: \(contentLength ?? body.count)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Cache-Control: no-cache\r\n"
        header += "Connection: close\r\n\r\n"
        var out = Data(header.utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }

    static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "json": return "application/json"
        case "webmanifest": return "application/manifest+json"
        default: return "application/octet-stream"
        }
    }
}
