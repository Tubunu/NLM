import Foundation

/// Public unauthenticated metadata search, charts, hot playlists, comments & lyrics fetcher.
/// Contains zero proprietary keys, cookies, or bypass tokens.
enum CloudCatalogSearchService {
    private static let desktopUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    static let builtinCharts: [(id: String, name: String, desc: String, palette: [String])] = [
        ("19723756", "飙升榜", "今日热度飙升 Top 100", ["#5B1E28", "#291218", "#E06D7D"]),
        ("3778678", "热歌榜", "全网高口碑热播循环", ["#27293D", "#181924", "#9A9CEA"]),
        ("3779629", "新歌榜", "本周热门新曲速递", ["#1A383A", "#0F2224", "#7BC6B7"]),
        ("2884035", "原创榜", "独立音乐人原创精选", ["#3B2E5A", "#1C152B", "#C084FC"]),
        ("2250011882", "抖音热歌榜", "短视频热门旋律集合", ["#4A1D3D", "#210B1B", "#FF7EB6"]),
        ("2809513713", "欧美热歌榜", "欧美流行与榜单金曲", ["#1E3354", "#0E1A2E", "#70A1FF"]),
        ("991319590", "说唱榜", "中文说唱与节奏先锋", ["#3D2616", "#1C1109", "#F7B731"]),
        ("1978921795", "电音榜", "EDM 与舞曲能量榜", ["#143347", "#091824", "#45AAF2"]),
        ("71384707", "古典榜", "古典乐与交响选辑", ["#362F28", "#1A1612", "#D1B38A"]),
        ("71385702", "ACG 音乐榜", "二次元与动漫原声热榜", ["#1C2E4A", "#0E1829", "#74B9FF"]),
        ("2617766278", "怀旧金曲榜", "华语经典岁月留声", ["#422C1D", "#20140C", "#E0A96D"]),
        ("5338990334", "影视金曲榜", "电影与剧集原声精选", ["#283440", "#141A21", "#95AFC0"])
    ]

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

    // MARK: - Live Discovery: Hot Playlists, Charts, Albums, Details, Lyrics & Comments
    static func fetchHotPlaylists(category: String = "全部", limit: Int = 12, offset: Int = 0) async -> [Playlist] {
        var comps = URLComponents(string: "https://music.163.com/api/playlist/list")
        comps?.queryItems = [
            URLQueryItem(name: "cat", value: category),
            URLQueryItem(name: "order", value: "hot"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://music.163.com/"]),
              let items = json["playlists"] as? [[String: Any]] else { return [] }

        return items.compactMap { item in
            guard let rawID = item["id"] else { return nil }
            let idStr = "\(rawID)"
            let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !idStr.isEmpty, !name.isEmpty else { return nil }
            let cover = httpsCover(item["coverImgUrl"] as? String) ?? ""
            let trackCount = (item["trackCount"] as? Int) ?? 0
            return Playlist(
                id: "cloud_wy_\(idStr)",
                name: name,
                platform: category == "全部" ? "云端精选" : category,
                coverURL: cover,
                isAccountSynced: false,
                trackCount: trackCount
            )
        }
    }

    static func searchPlaylists(query: String, limit: Int = 15) async -> [Playlist] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var comps = URLComponents(string: "https://music.163.com/api/cloudsearch/pc")
        comps?.queryItems = [
            URLQueryItem(name: "s", value: trimmed),
            URLQueryItem(name: "type", value: "1000"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: "0")
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://music.163.com/"]),
              let result = json["result"] as? [String: Any],
              let items = result["playlists"] as? [[String: Any]] else { return [] }

        return items.compactMap { item in
            guard let rawID = item["id"] else { return nil }
            let idStr = "\(rawID)"
            let name = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !idStr.isEmpty, !name.isEmpty else { return nil }
            let cover = httpsCover(item["coverImgUrl"] as? String) ?? ""
            let trackCount = (item["trackCount"] as? Int) ?? 0
            return Playlist(
                id: "cloud_wy_\(idStr)",
                name: name,
                platform: "云端歌单",
                coverURL: cover,
                isAccountSynced: false,
                trackCount: trackCount
            )
        }
    }

    static func fetchAlbumDetail(albumID: String) async -> AlbumDetail? {
        let cleanID = albumID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, cleanID.allSatisfy(\.isNumber),
              let url = URL(string: "https://music.163.com/api/album/\(cleanID)"),
              let json = await fetchJSON(url: url, headers: ["Referer": "https://music.163.com/"]),
              let album = json["album"] as? [String: Any] else { return nil }

        let name = (album["name"] as? String) ?? "专辑 \(cleanID)"
        let artist = ((album["artist"] as? [String: Any])?["name"] as? String) ?? "未知歌手"
        let cover = httpsCover(album["picUrl"] as? String) ?? ""
        let desc = (album["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pubMs = (album["publishTime"] as? Double) ?? 0
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let pubStr = pubMs > 0 ? fmt.string(from: Date(timeIntervalSince1970: pubMs / 1000.0)) : ""
        let rawSongs = (json["songs"] as? [[String: Any]]) ?? []
        let tracks = rawSongs.compactMap { parseWYSongObject($0) }
        return AlbumDetail(id: cleanID, name: name, artist: artist, coverURL: cover, description: desc, publishDate: pubStr, tracks: tracks)
    }

    static func normalizeTitleArtistKey(title: String, artist: String) -> String {
        "\(normalizeText(title))::\(normalizeText(artist))"
    }

    static func fetchPlaylistDetail(wyPlaylistID: String, limit: Int = 100) async -> (playlist: Playlist, tracks: [Track])? {
        let cleanID = wyPlaylistID.replacingOccurrences(of: "cloud_wy_", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, cleanID.allSatisfy(\.isNumber) else { return nil }

        var comps = URLComponents(string: "https://music.163.com/api/playlist/detail")
        comps?.queryItems = [URLQueryItem(name: "id", value: cleanID)]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://music.163.com/"]) else { return nil }

        let body = (json["result"] as? [String: Any]) ?? (json["playlist"] as? [String: Any])
        guard let body, let rawTracks = body["tracks"] as? [[String: Any]] else { return nil }

        let plName = (body["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "歌单 \(cleanID)"
        let plCover = httpsCover(body["coverImgUrl"] as? String) ?? ""

        let tracks: [Track] = rawTracks.prefix(limit).compactMap { item in
            parseWYSongObject(item)
        }
        let pl = Playlist(
            id: "cloud_wy_\(cleanID)",
            name: plName,
            platform: "网易云",
            coverURL: plCover,
            isAccountSynced: false,
            trackCount: tracks.count
        )
        return (pl, tracks)
    }

    static func parsePlaylistIDFromInput(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.allSatisfy(\.isNumber) {
            return trimmed
        }
        if let rx = try? NSRegularExpression(pattern: "(?:playlist/|/wy/|id=)(\\d{4,16})"),
           let match = rx.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)),
           match.numberOfRanges > 1 {
            return (trimmed as NSString).substring(with: match.range(at: 1))
        }
        return nil
    }

    static func resolveWYSongID(for track: Track) async -> String? {
        if track.platform.lowercased() == "wy" {
            let candidate = track.extraMeta["songmid"] ?? track.id
            if !candidate.isEmpty, candidate.allSatisfy(\.isNumber) {
                return candidate
            }
        }
        let query = "\(track.title) \(track.artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        let hits = await searchWY(query: query, limit: 1)
        return hits.first?.id
    }

    static func fetchWYLyricsRaw(songID: String) async -> (lrc: String, tlyric: String?, romalrc: String?)? {
        let cleanID = songID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, cleanID.allSatisfy(\.isNumber) else { return nil }
        var comps = URLComponents(string: "https://music.163.com/api/song/lyric")
        comps?.queryItems = [
            URLQueryItem(name: "id", value: cleanID),
            URLQueryItem(name: "lv", value: "1"),
            URLQueryItem(name: "tv", value: "1"),
            URLQueryItem(name: "rv", value: "1")
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://music.163.com/"]),
              let lrc = (json["lrc"] as? [String: Any])?["lyric"] as? String,
              !lrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let tlyric = (json["tlyric"] as? [String: Any])?["lyric"] as? String
        let romalrc = (json["romalrc"] as? [String: Any])?["lyric"] as? String
        return (lrc, tlyric, romalrc)
    }

    static func fetchWYComments(songID: String, limit: Int = 25) async -> [SongComment] {
        let cleanID = songID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, cleanID.allSatisfy(\.isNumber) else { return [] }
        var comps = URLComponents(string: "https://music.163.com/api/v1/resource/comments/R_SO_4_\(cleanID)")
        comps?.queryItems = [URLQueryItem(name: "limit", value: String(limit))]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://music.163.com/"]) else { return [] }

        let hot = json["hotComments"] as? [[String: Any]] ?? []
        let recent = json["comments"] as? [[String: Any]] ?? []
        let combined = hot.isEmpty ? recent : (hot + recent.prefix(10))

        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"

        var seen: Set<String> = []
        var out: [SongComment] = []
        for item in combined {
            let cid = item["commentId"].map { "\($0)" } ?? UUID().uuidString
            guard !seen.contains(cid),
                  let content = (item["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !content.isEmpty else { continue }
            seen.insert(cid)
            let user = (item["user"] as? [String: Any])?["nickname"] as? String ?? "乐迷"
            let likes = (item["likedCount"] as? Int) ?? 0
            let timeMs = (item["time"] as? Double) ?? 0
            let timeStr = (item["timeStr"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? (timeMs > 0 ? fmt.string(from: Date(timeIntervalSince1970: timeMs / 1000.0)) : "")
            out.append(SongComment(id: cid, author: user, content: content, likes: likes, timeLabel: timeStr))
        }
        return out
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
        var comps = URLComponents(string: "https://music.163.com/api/cloudsearch/pc")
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

        return songs.compactMap { parseWYSongObject($0) }
    }

    private static func parseWYSongObject(_ item: [String: Any]) -> Track? {
        guard let rawId = item["id"] else { return nil }
        let id = "\(rawId)"
        let title = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty, !title.isEmpty else { return nil }
        let artistList = (item["ar"] as? [[String: Any]]) ?? (item["artists"] as? [[String: Any]]) ?? []
        let artists = artistList.compactMap { $0["name"] as? String }.joined(separator: " / ")
        let albumDict = (item["al"] as? [String: Any]) ?? (item["album"] as? [String: Any])
        let album = (albumDict?["name"] as? String) ?? ""
        let albumId = albumDict?["id"].map { "\($0)" } ?? ""
        let picUrl = httpsCover(albumDict?["picUrl"] as? String)
        let durationMs = (item["dt"] as? Int) ?? (item["duration"] as? Int) ?? 210_000
        return Track(
            id: id,
            title: title,
            artist: artists.isEmpty ? "未知歌手" : artists,
            album: album,
            durationMs: max(1000, durationMs),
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

    private static func searchKG(query: String, limit: Int) async -> [Track] {
        var comps = URLComponents(string: "https://songsearch.kugou.com/song_search_v2")
        comps?.queryItems = [
            URLQueryItem(name: "keyword", value: query),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: String(limit)),
            URLQueryItem(name: "platform", value: "WebFilter")
        ]
        guard let url = comps?.url,
              let json = await fetchJSON(url: url, headers: ["Referer": "https://www.kugou.com/"]),
              let data = json["data"] as? [String: Any],
              let lists = data["lists"] as? [[String: Any]] else { return [] }

        return lists.compactMap { item in
            let hash = ((item["FileHash"] as? String) ?? "").lowercased()
            guard !hash.isEmpty else { return nil }
            let hqhash = ((item["HQFileHash"] as? String) ?? "").lowercased()
            let sqhash = ((item["SQFileHash"] as? String) ?? "").lowercased()
            let title = stripMarkup((item["SongName"] as? String) ?? (item["FileName"] as? String) ?? "")
            let singer = stripMarkup((item["SingerName"] as? String) ?? "未知歌手")
            let album = stripMarkup((item["AlbumName"] as? String) ?? "")
            let albumId = (item["AlbumID"] as? String) ?? ""
            let sec = (item["Duration"] as? Int) ?? 210
            let rawImg = (item["Image"] as? String)?.replacingOccurrences(of: "{size}", with: "400")
            let cover = httpsCover(rawImg)
            var meta: [String: String] = ["hash": hash, "songmid": hash]
            if !hqhash.isEmpty { meta["hqhash"] = hqhash }
            if !sqhash.isEmpty { meta["sqhash"] = sqhash }
            if !albumId.isEmpty { meta["albumId"] = albumId }
            return Track(
                id: hash,
                title: title.isEmpty ? hash : title,
                artist: singer.isEmpty ? "未知歌手" : singer,
                album: album,
                durationMs: max(1, sec) * 1000,
                platform: "kg",
                sourceID: "lx_cloud",
                sourceLabel: displayLabel(for: "kg"),
                quality: !sqhash.isEmpty ? .lossless : .high,
                streamURL: nil,
                coverURL: cover,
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
            let picRaw = (item["hts_MVPIC"] as? String) ?? (item["web_albumpic_short"] as? String)
            let cover: String? = {
                guard let picRaw, !picRaw.isEmpty else { return nil }
                if picRaw.hasPrefix("http") { return httpsCover(picRaw) }
                return "https://img2.kuwo.cn/star/albumcover/\(picRaw)"
            }()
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
                coverURL: cover,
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
            let cover = httpsCover(item["cover"] as? String)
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
    private static func httpsCover(_ raw: String?) -> String? {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return raw.replacingOccurrences(of: "http://", with: "https://")
    }

    private static func stripMarkup(_ s: String) -> String {
        decodeHTMLEntities(s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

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
