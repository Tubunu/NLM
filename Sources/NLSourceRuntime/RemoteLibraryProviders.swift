import CryptoKit
import Foundation

final class NavidromeSubsonicProvider: MusicSourceProvider, @unchecked Sendable {
    let config: RemoteServerConfig
    private let password: String

    var id: String { config.id }
    var displayName: String { config.name }
    let capabilities: SourceCapabilities = [.search, .playlists, .resolveURL, .lyrics]

    init(config: RemoteServerConfig, password: String) {
        self.config = config
        self.password = password
    }

    private func authQueryItems() -> [URLQueryItem] {
        let salt = String(UUID().uuidString.prefix(8))
        let tokenData = Data((password + salt).utf8)
        let md5Hex = Insecure.MD5.hash(data: tokenData).map { String(format: "%02x", $0) }.joined()
        return [
            URLQueryItem(name: "u", value: config.username),
            URLQueryItem(name: "t", value: md5Hex),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: "1.16.1"),
            URLQueryItem(name: "c", value: "NLmusic-iOS"),
            URLQueryItem(name: "f", value: "json")
        ]
    }

    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        guard var comps = URLComponents(string: "\(config.baseURL)/rest/search3") else { return [] }
        comps.queryItems = authQueryItems() + [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "songCount", value: "\(limit)")
        ]
        guard let url = comps.url else { return [] }
        let (data, _) = try await URLSession.shared.data(from: url)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let root = json["subsonic-response"] as? [String: Any],
              let searchResult = root["searchResult3"] as? [String: Any],
              let songs = searchResult["song"] as? [[String: Any]] else { return [] }

        return songs.compactMap { item in
            guard let id = item["id"] as? String, let title = item["title"] as? String else { return nil }
            let artist = item["artist"] as? String ?? "未知歌手"
            let album = item["album"] as? String ?? "未知专辑"
            let duration = (item["duration"] as? Int ?? 180) * 1000
            let coverId = item["coverArt"] as? String
            var streamComps = URLComponents(string: "\(config.baseURL)/rest/stream")
            streamComps?.queryItems = authQueryItems() + [URLQueryItem(name: "id", value: id)]
            var coverComps = URLComponents(string: "\(config.baseURL)/rest/getCoverArt")
            if let coverId { coverComps?.queryItems = authQueryItems() + [URLQueryItem(name: "id", value: coverId)] }

            return Track(
                id: id,
                title: title,
                artist: artist,
                album: album,
                durationMs: duration,
                platform: "Navidrome",
                sourceID: config.id,
                sourceLabel: config.name,
                quality: .lossless,
                streamURL: streamComps?.url?.absoluteString,
                coverURL: coverId != nil ? coverComps?.url?.absoluteString : nil,
                localBookmarkData: nil,
                paletteHex: ["#1E3A5F", "#4B3B6B", "#8ECAE6"],
                inlineLyrics: nil
            )
        }
    }

    func resolveAudioURL(track: Track, quality: AudioQuality) async throws -> ResolvedAudioStream? {
        guard let raw = track.streamURL, let url = URL(string: raw) else { return nil }
        return ResolvedAudioStream(url: url, quality: quality, sourceID: config.id, sourceLabel: config.name, isPreview: false, verifiedDurationSec: track.durationSeconds)
    }

    func fetchLyrics(track: Track) async throws -> String? { nil }
}

final class WebDAVMusicProvider: MusicSourceProvider, @unchecked Sendable {
    let config: RemoteServerConfig
    private let password: String

    var id: String { config.id }
    var displayName: String { config.name }
    let capabilities: SourceCapabilities = [.search, .resolveURL]

    init(config: RemoteServerConfig, password: String) {
        self.config = config
        self.password = password
    }

    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        guard let url = URL(string: config.baseURL) else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.httpMethod = "PROPFIND"
        req.setValue("1", forHTTPHeaderField: "Depth")
        let token = Data("\(config.username):\(password)".utf8).base64EncodedString()
        req.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")

        let (data, _) = try await URLSession.shared.data(for: req)
        let xml = String(data: data, encoding: .utf8) ?? ""
        let pattern = "<(?:D:)?href>([^<]+\\.(?:mp3|flac|m4a|wav))</(?:D:)?href>"
        guard let rx = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let matches = rx.matches(in: xml, range: NSRange(xml.startIndex..<xml.endIndex, in: xml))
        var tracks: [Track] = []
        for m in matches.prefix(limit) {
            guard let r = Range(m.range(at: 1), in: xml) else { continue }
            let href = String(xml[r])
            let decodedName = href.components(separatedBy: "/").last?.removingPercentEncoding ?? href
            if !query.isEmpty && !decodedName.localizedCaseInsensitiveContains(query) { continue }
            let fullURL = href.hasPrefix("http") ? href : "\(config.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(href.trimmingCharacters(in: CharacterSet(charactersIn: "/")))"
            tracks.append(
                Track(
                    id: href,
                    title: (decodedName as NSString).deletingPathExtension,
                    artist: "WebDAV 曲库",
                    album: config.name,
                    durationMs: 200_000,
                    platform: "WebDAV",
                    sourceID: config.id,
                    sourceLabel: config.name,
                    quality: decodedName.lowercased().hasSuffix(".flac") ? .lossless : .high,
                    streamURL: fullURL,
                    coverURL: nil,
                    localBookmarkData: nil,
                    paletteHex: ["#0F2D3C", "#23596B", "#90C2D8"],
                    inlineLyrics: nil
                )
            )
        }
        return tracks
    }

    func resolveAudioURL(track: Track, quality: AudioQuality) async throws -> ResolvedAudioStream? {
        guard let raw = track.streamURL, let url = URL(string: raw) else { return nil }
        return ResolvedAudioStream(url: url, quality: track.quality, sourceID: config.id, sourceLabel: config.name, isPreview: false, verifiedDurationSec: track.durationSeconds)
    }

    func fetchLyrics(track: Track) async throws -> String? { nil }
}
