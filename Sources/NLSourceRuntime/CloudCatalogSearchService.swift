import Foundation

/// Public unauthenticated metadata search & cross-platform matcher for imported LX UserApi v2 runtimes.
/// Contains zero proprietary keys, cookies, or bypass tokens.
enum CloudCatalogSearchService {
    private static let desktopUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    static func search(query: String, channels: [String], limitPerChannel: Int = 10) async -> [Track] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !channels.isEmpty else { return [] }

        let uniqueChannels = deduplicateOrdered(channels.map { $0.lowercased() })
        var buckets: [String: [Track]] = [:]

        await withTaskGroup(of: (String, [Track]).self) { group in
            for ch in uniqueChannels {
                group.addTask {
                    let tracks = await searchChannel(ch, query: trimmed, limit: limitPerChannel)
                    return (ch, tracks)
                }
            }
            for await (ch, list) in group {
                buckets[ch] = list
            }
        }

        // Interleave results across platforms in caller priority order for balanced discovery
        var merged: [Track] = []
        let maxCount = buckets.values.map(\.count).max() ?? 0
        for rowIdx in 0..<maxCount {
            for ch in uniqueChannels {
                if let list = buckets[ch], rowIdx < list.count {
                    merged.append(list[rowIdx])
                }
            }
        }
        return merged
    }

    static func findCrossPlatformCandidates(for track: Track, targetChannels: [String]) async -> [Track] {
        let query = "\(track.title) \(track.artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !targetChannels.isEmpty else { return [] }

        let orderedTargets = deduplicateOrdered(targetChannels.map { $0.lowercased() })
        var bestByChannel: [String: Track] = [:]

        await withTaskGroup(of: (String, Track?).self) { group in
            for ch in orderedTargets {
                group.addTask {
                    let items = await searchChannel(ch, query: query, limit: 5)
                    let ranked = items
                        .map { ($0, matchScore(reference: track, candidate: $0)) }
                        .filter { $0.1 >= 25 }
                        .sorted { $0.1 > $1.1 }
                    return (ch, ranked.first?.0)
                }
            }
            for await (ch, candidate) in group {
                if let candidate {
                    bestByChannel[ch] = candidate
                }
            }
        }

        return orderedTargets.compactMap { bestByChannel[$0] }
    }

    static func defaultPlaybackHeaders(for channel: String) -> [String: String] {
        switch channel.lowercased() {
        case "wy":
            return ["Referer": "https://music.163.com/", "Origin": "https://music.163.com", "User-Agent": desktopUA]
        case "kw":
            return ["Referer": "https://www.kuwo.cn/", "User-Agent": desktopUA]
        case "kg":
            return ["Referer": "https://m.kugou.com/", "User-Agent": desktopUA]
        case "mg":
            return ["Referer": "https://music.migu.cn/", "User-Agent": desktopUA]
        case "tx":
            return ["Referer": "https://y.qq.com/", "Origin": "https://y.qq.com", "User-Agent": desktopUA]
        default:
            return ["User-Agent": desktopUA]
        }
    }

    static func displayLabel(for channel: String) -> String {
        switch channel.lowercased() {
        case "wy": return "网易云 · 直连"
        case "kw": return "酷我 · 直连"
        case "kg": return "酷狗 · 直连"
        case "mg": return "咪咕 · 直连"
        case "tx": return "QQ · 直连"
        case "qs": return "汽水 · 直连"
        default: return "\(channel.uppercased()) · 直连"
        }
    }

    // MARK: - Per-Channel Public Catalog Adapters
    private static func searchChannel(_ channel: String, query: String, limit: Int) async -> [Track] {
        switch channel.lowercased() {
        case "wy": return await searchWY(query: query, limit: limit)
        case "kg": return await searchKG(query: query, limit: limit)
        case "kw": return await searchKW(query: query, limit: limit)
        case "tx": return await searchTX(query: query, limit: limit)
        case "mg": return await searchMG(query: query, limit: limit)
        default: return []
        }
    }

    private static func searchWY(query: String, limit: Int) async -> [Track] {
        var comps = URLComponents(string: "https://music.163.com/api/search/get/web")
        comps?.queryItems = [
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: "0")
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://music.163.com/"]),
              let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]] else { return [] }

        return songs.compactMap { item in
            guard let rawId = item["id"] else { return nil }
            let id = "\(rawId)"
            let title = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !id.isEmpty, !title.isEmpty else { return nil }
            let artists = (item["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " / ")
            let albumDict = item["album"] as? [String: Any]
            let album = (albumDict?["name"] as? String) ?? ""
            let albumId = albumDict?["id"].map { "\($0)" } ?? ""
            let picUrl = (albumDict?["picUrl"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
            let durationMs = (item["duration"] as? Int) ?? 210_000
            return Track(
                id: id,
                title: title,
                artist: artists.isEmpty ? "未知歌手" : artists,
                album: album,
                durationMs: durationMs,
                platform: "wy",
                sourceID: "lx_cloud",
                sourceLabel: displayLabel(for: "wy"),
                quality: .high,
                streamURL: nil,
                coverURL: picUrl,
                localBookmarkData: nil,
                paletteHex: ["#4E1D2A", "#26121A", "#E26D7A"],
                inlineLyrics: nil,
                extraMeta: ["songmid": id, "songId": id, "albumId": albumId]
            )
        }
    }

    private static func searchKG(query: String, limit: Int) async -> [Track] {
        var comps = URLComponents(string: "https://mobilecdn.kugou.com/api/v3/search/song")
        comps?.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "keyword", value: query),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: String(limit))
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://m.kugou.com/"]),
              let data = json["data"] as? [String: Any],
              let info = data["info"] as? [[String: Any]] else { return [] }

        return info.compactMap { item in
            let hash = ((item["hash"] as? String) ?? "").lowercased()
            guard !hash.isEmpty else { return nil }
            let hqhash = ((item["320hash"] as? String) ?? "").lowercased()
            let sqhash = ((item["sqhash"] as? String) ?? "").lowercased()
            let title = (item["songname"] as? String) ?? (item["filename"] as? String) ?? ""
            let singer = (item["singername"] as? String) ?? "未知歌手"
            let album = (item["album_name"] as? String) ?? ""
            let albumId = (item["album_id"] as? String) ?? ""
            let sec = (item["duration"] as? Int) ?? 210
            var meta: [String: String] = ["hash": hash, "songmid": hash]
            if !hqhash.isEmpty { meta["hqhash"] = hqhash }
            if !sqhash.isEmpty { meta["sqhash"] = sqhash }
            if !albumId.isEmpty { meta["albumId"] = albumId }
            return Track(
                id: hash,
                title: title.isEmpty ? hash : title,
                artist: singer,
                album: album,
                durationMs: max(1, sec) * 1000,
                platform: "kg",
                sourceID: "lx_cloud",
                sourceLabel: displayLabel(for: "kg"),
                quality: !sqhash.isEmpty ? .lossless : .high,
                streamURL: nil,
                coverURL: nil,
                localBookmarkData: nil,
                paletteHex: ["#1B3554", "#101E33", "#64A8E0"],
                inlineLyrics: nil,
                extraMeta: meta
            )
        }
    }

    private static func searchKW(query: String, limit: Int) async -> [Track] {
        var comps = URLComponents(string: "https://search.kuwo.cn/r.s")
        comps?.queryItems = [
            URLQueryItem(name: "all", value: query),
            URLQueryItem(name: "ft", value: "music"),
            URLQueryItem(name: "rformat", value: "json"),
            URLQueryItem(name: "encoding", value: "utf8"),
            URLQueryItem(name: "rn", value: String(limit)),
            URLQueryItem(name: "pn", value: "0"),
            URLQueryItem(name: "vipver", value: "1")
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://www.kuwo.cn/"], allowSingleQuoteFix: true),
              let abslist = json["abslist"] as? [[String: Any]] else { return [] }

        return abslist.compactMap { item in
            let rawRid = ((item["MUSICRID"] as? String) ?? "").replacingOccurrences(of: "MUSIC_", with: "")
            let rid = rawRid.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rid.isEmpty else { return nil }
            let title = decodeHTMLEntities((item["SONGNAME"] as? String) ?? (item["NAME"] as? String) ?? "")
            let artist = decodeHTMLEntities((item["ARTIST"] as? String) ?? "未知歌手")
            let album = decodeHTMLEntities((item["ALBUM"] as? String) ?? "")
            let durationSec = Int("\(item["DURATION"] ?? "210")") ?? 210
            let albumId = (item["ALBUMID"] as? String) ?? ""
            return Track(
                id: rid,
                title: title.isEmpty ? rid : title,
                artist: artist,
                album: album,
                durationMs: max(1, durationSec) * 1000,
                platform: "kw",
                sourceID: "lx_cloud",
                sourceLabel: displayLabel(for: "kw"),
                quality: .lossless,
                streamURL: nil,
                coverURL: nil,
                localBookmarkData: nil,
                paletteHex: ["#4B3818", "#261C0D", "#E8B95C"],
                inlineLyrics: nil,
                extraMeta: ["rid": rid, "songmid": rid, "albumId": albumId]
            )
        }
    }

    private static func searchTX(query: String, limit: Int) async -> [Track] {
        var comps = URLComponents(string: "https://c.y.qq.com/soso/fcgi-bin/client_search_cp")
        comps?.queryItems = [
            URLQueryItem(name: "w", value: query),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "p", value: "1"),
            URLQueryItem(name: "n", value: String(limit))
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://y.qq.com/"]),
              let data = json["data"] as? [String: Any],
              let song = data["song"] as? [String: Any],
              let list = song["list"] as? [[String: Any]] else { return [] }

        return list.compactMap { item in
            guard let mid = item["songmid"] as? String, !mid.isEmpty else { return nil }
            let title = (item["songname"] as? String) ?? ""
            let singers = (item["singer"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " / ")
            let album = (item["albumname"] as? String) ?? ""
            let albumMid = (item["albummid"] as? String) ?? ""
            let interval = (item["interval"] as? Int) ?? 210
            let cover = albumMid.isEmpty ? nil : "https://y.gtimg.cn/music/photo_new/T002R300x300M000\(albumMid).jpg"
            return Track(
                id: mid,
                title: title.isEmpty ? mid : title,
                artist: singers.isEmpty ? "未知歌手" : singers,
                album: album,
                durationMs: max(1, interval) * 1000,
                platform: "tx",
                sourceID: "lx_cloud",
                sourceLabel: displayLabel(for: "tx"),
                quality: .high,
                streamURL: nil,
                coverURL: cover,
                localBookmarkData: nil,
                paletteHex: ["#133B2E", "#0A211A", "#5AC896"],
                inlineLyrics: nil,
                extraMeta: ["songmid": mid, "mid": mid, "albumId": albumMid]
            )
        }
    }

    private static func searchMG(query: String, limit: Int) async -> [Track] {
        var comps = URLComponents(string: "https://m.music.migu.cn/migu/remoting/scr_search_tag")
        comps?.queryItems = [
            URLQueryItem(name: "rows", value: String(limit)),
            URLQueryItem(name: "type", value: "2"),
            URLQueryItem(name: "keyword", value: query),
            URLQueryItem(name: "pgc", value: "1")
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://m.music.migu.cn/"]),
              let musics = json["musics"] as? [[String: Any]] else { return [] }

        return musics.compactMap { item in
            let copyrightId = (item["copyrightId"] as? String) ?? ""
            let songId = (item["id"] as? String) ?? ""
            let contentId = (item["contentId"] as? String) ?? copyrightId
            let primaryId = !contentId.isEmpty ? contentId : songId
            guard !primaryId.isEmpty else { return nil }
            let title = (item["songName"] as? String) ?? ""
            let artist = (item["singerName"] as? String) ?? "未知歌手"
            let album = (item["albumName"] as? String) ?? ""
            let albumId = (item["albumId"] as? String) ?? ""
            let cover = (item["cover"] as? String)?.replacingOccurrences(of: "http://", with: "https://")
            var meta: [String: String] = ["songmid": primaryId]
            if !contentId.isEmpty { meta["contentId"] = contentId }
            if !copyrightId.isEmpty { meta["copyrightId"] = copyrightId }
            if !songId.isEmpty { meta["songId"] = songId }
            if !albumId.isEmpty { meta["albumId"] = albumId }
            return Track(
                id: primaryId,
                title: title.isEmpty ? primaryId : title,
                artist: artist,
                album: album,
                durationMs: 210_000,
                platform: "mg",
                sourceID: "lx_cloud",
                sourceLabel: displayLabel(for: "mg"),
                quality: .lossless,
                streamURL: nil,
                coverURL: cover,
                localBookmarkData: nil,
                paletteHex: ["#3C1B47", "#200D26", "#D97BF2"],
                inlineLyrics: nil,
                extraMeta: meta
            )
        }
    }

    // MARK: - Helpers
    private static func fetchJSON(url: URL, headers: [String: String], allowSingleQuoteFix: Bool = false) async -> [String: Any]? {
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json,text/plain,*/*", forHTTPHeaderField: "Accept")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else { return nil }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        if allowSingleQuoteFix, let raw = String(data: data, encoding: .utf8) {
            let normalized = normalizeSingleQuotedJSON(raw)
            if let fixedData = normalized.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: fixedData) as? [String: Any] {
                return obj
            }
        }
        return nil
    }

    private static func normalizeSingleQuotedJSON(_ raw: String) -> String {
        var out = ""
        out.reserveCapacity(raw.count)
        var inSingle = false
        var inDouble = false
        var prevBackslash = false
        for ch in raw {
            if prevBackslash {
                out.append(ch)
                prevBackslash = false
                continue
            }
            if ch == "\\" {
                out.append(ch)
                prevBackslash = true
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
                out.append(ch)
            } else if ch == "'" && !inDouble {
                inSingle.toggle()
                out.append("\"")
            } else if ch == "\"" && inSingle {
                out.append("\\\"")
            } else {
                out.append(ch)
            }
        }
        return out
    }

    private static func decodeHTMLEntities(_ str: String) -> String {
        str.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }

    private static func matchScore(reference: Track, candidate: Track) -> Int {
        let refTitle = normalizeText(reference.title)
        let candTitle = normalizeText(candidate.title)
        guard !refTitle.isEmpty, !candTitle.isEmpty else { return 0 }

        var score = 0
        if refTitle == candTitle {
            score += 60
        } else if candTitle.contains(refTitle) || refTitle.contains(candTitle) {
            score += 36
        } else {
            return 0
        }

        let refArtist = normalizeText(reference.artist)
        let candArtist = normalizeText(candidate.artist)
        if !refArtist.isEmpty && !candArtist.isEmpty {
            if refArtist == candArtist || candArtist.contains(refArtist) || refArtist.contains(candArtist) {
                score += 30
            } else {
                let tokens = refArtist.split(separator: " ")
                if tokens.contains(where: { !$0.isEmpty && candArtist.contains($0) }) {
                    score += 20
                }
            }
        }

        let deltaMs = abs(reference.durationMs - candidate.durationMs)
        if deltaMs <= 5_000 {
            score += 12
        } else if deltaMs <= 12_000 {
            score += 6
        }
        return score
    }

    private static func normalizeText(_ input: String) -> String {
        let cleaned = input.lowercased()
            .replacingOccurrences(of: "\\([^)]*\\)|\\[[^\\]]*\\]|（[^）]*）", with: "", options: .regularExpression)
        let scalars = cleaned.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func deduplicateOrdered(_ items: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for item in items where !item.isEmpty && !seen.contains(item) {
            seen.insert(item)
            result.append(item)
        }
        return result
    }
}
