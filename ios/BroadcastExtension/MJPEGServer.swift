import Foundation
import Network

/// Tiny HTTP server that pushes JPEG frames as `multipart/x-mixed-replace` (MJPEG),
/// which every browser (including car head-unit browsers) can display in an <img>.
final class MJPEGServer {
    private let port: UInt16
    private let queue = DispatchQueue(label: "cartv.mjpeg")
    private var listener: NWListener?
    private var clients: [ObjectIdentifier: Client] = [:]
    private var latestFrame: Data?
    private let boundary = "cartvframe"

    private final class Client {
        let connection: NWConnection
        var streaming = false
        var sending = false
        init(_ c: NWConnection) { connection = c }
    }

    init(port: UInt16) {
        self.port = port
    }

    /// Read from the capture thread; approximate is fine.
    var hasClients: Bool { queue.sync { clients.values.contains { $0.streaming } } }

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
        l.newConnectionHandler = { [weak self] conn in self?.accept(conn) }
        l.start(queue: queue)
        listener = l
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            clients.values.forEach { $0.connection.cancel() }
            clients.removeAll()
        }
    }

    func broadcast(jpeg: Data) {
        queue.async {
            self.latestFrame = jpeg
            for client in self.clients.values where client.streaming && !client.sending {
                self.send(frame: jpeg, to: client)
            }
        }
    }

    // MARK: - Private (all on `queue`)

    private func accept(_ conn: NWConnection) {
        let client = Client(conn)
        let key = ObjectIdentifier(conn)
        clients[key] = client
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.clients[key] = nil
            default: break
            }
        }
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, error in
            guard let self, error == nil, let data, let head = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            let path = head.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            if path.hasPrefix("/stream.mjpg") {
                self.startStream(client)
            } else if path.hasPrefix("/snapshot.jpg"), let frame = self.latestFrame {
                self.respond(conn, type: "image/jpeg", body: frame)
            } else {
                let html = """
                <!doctype html><meta name=viewport content="width=device-width,initial-scale=1">
                <title>CarTV Mirror</title><body style="margin:0;background:#000;display:grid;place-items:center;height:100vh">
                <img src="/stream.mjpg" style="max-width:100%;max-height:100vh;object-fit:contain"></body>
                """
                self.respond(conn, type: "text/html; charset=utf-8", body: Data(html.utf8))
            }
        }
    }

    private func startStream(_ client: Client) {
        let header = "HTTP/1.1 200 OK\r\n" +
            "Content-Type: multipart/x-mixed-replace; boundary=\(boundary)\r\n" +
            "Cache-Control: no-cache, no-store, must-revalidate\r\n" +
            "Pragma: no-cache\r\n" +
            "Access-Control-Allow-Origin: *\r\n" +
            "Connection: close\r\n\r\n"
        client.sending = true
        client.connection.send(content: Data(header.utf8), completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            client.sending = false
            if error != nil { client.connection.cancel(); return }
            client.streaming = true
            if let frame = self.latestFrame { self.send(frame: frame, to: client) }
        })
    }

    private func send(frame: Data, to client: Client) {
        var part = Data("--\(boundary)\r\nContent-Type: image/jpeg\r\nContent-Length: \(frame.count)\r\n\r\n".utf8)
        part.append(frame)
        part.append(Data("\r\n".utf8))
        client.sending = true
        client.connection.send(content: part, completion: .contentProcessed { error in
            client.sending = false
            if error != nil { client.connection.cancel() }
        })
    }

    private func respond(_ conn: NWConnection, type: String, body: Data) {
        var out = Data("HTTP/1.1 200 OK\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n".utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }
}
