import Foundation

struct Channel: Identifiable, Hashable, Codable {
    var id: String
    var name: String
    var url: String
    var logo: String
    var group: String
    var tvgId: String
    var duration: Double
    var userAgent: String?
    var referrer: String?
}

struct ParsedPlaylist {
    var attributes: [String: String] = [:]
    var channels: [Channel] = []
}

/// M3U / M3U8 IPTV playlist parser (same behaviour as web/js/m3u.js).
enum M3UParser {
    private static let attrRegex = try! NSRegularExpression(pattern: #"([a-zA-Z0-9_-]+)\s*=\s*"([^"]*)""#)

    static func parseAttributes(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let ns = text as NSString
        for m in attrRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result[ns.substring(with: m.range(at: 1)).lowercased()] = ns.substring(with: m.range(at: 2))
        }
        return result
    }

    /// Splits `attributes,title` at the first comma that is not inside quotes.
    static func splitExtinf(_ body: Substring) -> (Substring, Substring) {
        var inQuote = false
        var idx = body.startIndex
        while idx < body.endIndex {
            let c = body[idx]
            if c == "\"" { inQuote.toggle() }
            else if c == "," && !inQuote {
                return (body[body.startIndex..<idx], body[body.index(after: idx)...])
            }
            idx = body.index(after: idx)
        }
        return (body, "")
    }

    static func parse(_ text: String) -> ParsedPlaylist {
        var result = ParsedPlaylist()
        var pending: Channel?
        var pendingGroup = ""
        var userAgent: String?
        var referrer: String?

        var content = text
        if content.hasPrefix("\u{FEFF}") { content.removeFirst() }

        for raw in content.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }

            if line.hasPrefix("#EXTM3U") {
                result.attributes = parseAttributes(line)
            } else if line.hasPrefix("#EXTINF:") {
                let (left, title) = splitExtinf(line.dropFirst(8))
                let attrs = parseAttributes(String(left))
                let durationText = left.prefix { "-0123456789.".contains($0) }
                var name = title.trimmingCharacters(in: .whitespaces)
                if name.isEmpty { name = attrs["tvg-name"] ?? "" }
                pending = Channel(id: "", name: name, url: "", logo: attrs["tvg-logo"] ?? "",
                                  group: attrs["group-title"] ?? "", tvgId: attrs["tvg-id"] ?? "",
                                  duration: Double(durationText) ?? -1)
            } else if line.hasPrefix("#EXTGRP:") {
                pendingGroup = line.dropFirst(8).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("#EXTVLCOPT:") {
                let opt = line.dropFirst(11)
                if let eq = opt.firstIndex(of: "=") {
                    let key = opt[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = opt[opt.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                    if key == "http-user-agent" { userAgent = value }
                    if key == "http-referrer" || key == "http-referer" { referrer = value }
                }
            } else if line.hasPrefix("#") {
                continue
            } else {
                var ch = pending ?? Channel(id: "", name: "", url: "", logo: "", group: "", tvgId: "", duration: -1)
                if ch.group.isEmpty { ch.group = pendingGroup }
                if ch.group.isEmpty { ch.group = "未分類" }
                if ch.name.isEmpty { ch.name = guessName(line) }
                ch.url = line
                ch.id = fnv1a(line + "|" + ch.name)
                ch.userAgent = userAgent
                ch.referrer = referrer
                result.channels.append(ch)
                pending = nil
                pendingGroup = ""
                userAgent = nil
                referrer = nil
            }
        }
        return result
    }

    static func guessName(_ url: String) -> String {
        guard let u = URL(string: url) else { return url }
        let last = u.lastPathComponent.isEmpty || u.lastPathComponent == "/" ? (u.host ?? url) : u.lastPathComponent
        return last.replacingOccurrences(of: #"\.(m3u8?|ts|mp4)$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }

    /// FNV-1a over UTF-16 code units, base36 — matches the web app's ids.
    static func fnv1a(_ s: String) -> String {
        var h: UInt32 = 2_166_136_261
        for unit in s.utf16 {
            h ^= UInt32(unit)
            h = h &* 16_777_619
        }
        return String(h, radix: 36)
    }

    /// Groups channels preserving first-seen order.
    static func groups(_ channels: [Channel]) -> [String] {
        var seen = Set<String>()
        return channels.compactMap { seen.insert($0.group).inserted ? $0.group : nil }
    }
}
