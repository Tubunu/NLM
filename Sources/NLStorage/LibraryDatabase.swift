import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

actor LibraryDatabase {
    static let shared = LibraryDatabase()

    private var db: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    static let favoritesPlaylistID = "nl_favorites"
    static let auditionPlaylistID = "nl_audition"
    static let localPlaylistID = "nl_local"

    private init() {
        Task {
            await self.openAndMigrate()
        }
    }

    func openAndMigrate() {
        guard db == nil else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dbURL = docs.appendingPathComponent("nlmusic.sqlite")
        if sqlite3_open(dbURL.path, &db) != SQLITE_OK {
            RuntimeLog.shared.error("无法打开 SQLite 数据库: \(dbURL.lastPathComponent)")
            return
        }
        let sql = """
        CREATE TABLE IF NOT EXISTS playlists(
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            platform TEXT NOT NULL,
            cover TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS songs(
            playlist_id TEXT NOT NULL,
            ordinal INTEGER NOT NULL,
            song_key TEXT NOT NULL,
            payload TEXT NOT NULL,
            PRIMARY KEY(playlist_id, song_key)
        );
        CREATE INDEX IF NOT EXISTS songs_order ON songs(playlist_id, ordinal);
        CREATE TABLE IF NOT EXISTS listening(
            day TEXT NOT NULL,
            hour INTEGER NOT NULL,
            track_key TEXT NOT NULL,
            title TEXT NOT NULL,
            artist TEXT NOT NULL,
            platform TEXT NOT NULL,
            millis INTEGER NOT NULL DEFAULT 0,
            plays INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(day, hour, track_key)
        );
        CREATE INDEX IF NOT EXISTS idx_listening_song ON listening(track_key);
        CREATE TABLE IF NOT EXISTS preferred_sources(
            original_key TEXT PRIMARY KEY,
            preferred_source_id TEXT NOT NULL,
            preferred_track_json TEXT NOT NULL,
            updated_at INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS source_scripts(
            script_id TEXT PRIMARY KEY,
            payload TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS download_tasks(
            task_id TEXT PRIMARY KEY,
            payload TEXT NOT NULL,
            created_at INTEGER NOT NULL
        );
        """
        execute(sql)
        seedDefaultsIfNeeded()
        RuntimeLog.shared.info("SQLite 数据库初始化完成")
    }

    private func ensureOpen() {
        if db == nil { openAndMigrate() }
    }

    private func execute(_ sql: String) {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK, let errMsg {
            RuntimeLog.shared.error("SQL 错误: \(String(cString: errMsg))")
            sqlite3_free(errMsg)
        }
    }

    private func seedDefaultsIfNeeded() {
        let count = queryScalarInt("SELECT COUNT(*) FROM playlists;")
        guard count == 0 else { return }

        let defaults: [Playlist] = [
            Playlist(id: Self.favoritesPlaylistID, name: "我喜欢的音乐", platform: "LOCAL", coverURL: ""),
            Playlist(id: Self.auditionPlaylistID, name: "试听列表", platform: "LOCAL", coverURL: ""),
            Playlist(id: "pl_demo_hires", name: "深夜 Hi-Res 试音碟", platform: "Navidrome", coverURL: ""),
            Playlist(id: "pl_demo_spatial", name: "液态空间声场精选", platform: "LOCAL", coverURL: "")
        ]
        for pl in defaults { upsertPlaylistSync(pl) }

        let sampleTracks = DemoSeedTracks.all
        for (idx, t) in sampleTracks.enumerated() {
            upsertSongSync(playlistID: "pl_demo_hires", ordinal: idx, track: t)
            if idx < 2 {
                upsertSongSync(playlistID: Self.favoritesPlaylistID, ordinal: idx, track: t)
            }
            upsertSongSync(playlistID: Self.auditionPlaylistID, ordinal: idx, track: t)
        }
    }

    private func queryScalarInt(_ sql: String) -> Int {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(stmt, 0))
    }

    // MARK: - Playlists & Songs
    func fetchPlaylists() -> [Playlist] {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = "SELECT p.id, p.name, p.platform, p.cover, (SELECT COUNT(*) FROM songs s WHERE s.playlist_id = p.id) FROM playlists p ORDER BY p.rowid DESC;"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        var result: [Playlist] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = String(cString: sqlite3_column_text(stmt, 0))
            let name = String(cString: sqlite3_column_text(stmt, 1))
            let platform = String(cString: sqlite3_column_text(stmt, 2))
            let cover = String(cString: sqlite3_column_text(stmt, 3))
            let cnt = Int(sqlite3_column_int(stmt, 4))
            result.append(Playlist(id: id, name: name, platform: platform, coverURL: cover, isAccountSynced: platform != "LOCAL", trackCount: cnt))
        }
        return result
    }

    func upsertPlaylist(_ playlist: Playlist) {
        ensureOpen()
        upsertPlaylistSync(playlist)
    }

    private func upsertPlaylistSync(_ playlist: Playlist) {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = "INSERT OR REPLACE INTO playlists(id, name, platform, cover) VALUES(?,?,?,?);"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, playlist.id, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, playlist.name, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 3, playlist.platform, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 4, playlist.coverURL, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }

    func deletePlaylist(id: String) {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        if sqlite3_prepare_v2(db, "DELETE FROM songs WHERE playlist_id=?;", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt); stmt = nil
        if sqlite3_prepare_v2(db, "DELETE FROM playlists WHERE id=?;", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
    }

    func fetchSongs(playlistID: String) -> [Track] {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = "SELECT payload FROM songs WHERE playlist_id=? ORDER BY ordinal ASC;"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_text(stmt, 1, playlistID, -1, SQLITE_TRANSIENT)
        var list: [Track] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 0),
               let data = String(cString: cStr).data(using: .utf8),
               let track = try? decoder.decode(Track.self, from: data) {
                list.append(track)
            }
        }
        return list
    }

    func addSong(_ track: Track, to playlistID: String) {
        ensureOpen()
        let nextOrd = queryScalarInt("SELECT COALESCE(MAX(ordinal), -1) + 1 FROM songs WHERE playlist_id='\(playlistID.replacingOccurrences(of: "'", with: "''"))';")
        upsertSongSync(playlistID: playlistID, ordinal: nextOrd, track: track)
        if playlistID == Self.auditionPlaylistID {
            execute("DELETE FROM songs WHERE playlist_id='\(Self.auditionPlaylistID)' AND rowid NOT IN (SELECT rowid FROM songs WHERE playlist_id='\(Self.auditionPlaylistID)' ORDER BY ordinal DESC LIMIT 100);")
        }
    }

    func removeSong(songKey: String, from playlistID: String) {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "DELETE FROM songs WHERE playlist_id=? AND song_key=?;", -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, playlistID, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, songKey, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }

    func isFavorite(songKey: String) -> Bool {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM songs WHERE playlist_id=? AND song_key=? LIMIT 1;", -1, &stmt, nil) == SQLITE_OK else { return false }
        sqlite3_bind_text(stmt, 1, Self.favoritesPlaylistID, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, songKey, -1, SQLITE_TRANSIENT)
        return sqlite3_step(stmt) == SQLITE_ROW
    }

    private func upsertSongSync(playlistID: String, ordinal: Int, track: Track) {
        guard let data = try? encoder.encode(track), let json = String(data: data, encoding: .utf8) else { return }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = "INSERT OR REPLACE INTO songs(playlist_id, ordinal, song_key, payload) VALUES(?,?,?,?);"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, playlistID, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int(stmt, 2, Int32(ordinal))
        sqlite3_bind_text(stmt, 3, track.songKey, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 4, json, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }

    // MARK: - Listening Analytics
    func recordListening(track: Track, deltaMillis: Int64, playIncrement: Int) {
        ensureOpen()
        let now = Date()
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "yyyy-MM-dd"
        let day = dayFmt.string(from: now)
        let hour = Calendar.current.component(.hour, from: now)

        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = """
        INSERT INTO listening(day, hour, track_key, title, artist, platform, millis, plays)
        VALUES(?,?,?,?,?,?,?,?)
        ON CONFLICT(day, hour, track_key) DO UPDATE SET
            millis = millis + excluded.millis,
            plays = plays + excluded.plays;
        """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, day, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int(stmt, 2, Int32(hour))
        sqlite3_bind_text(stmt, 3, track.songKey, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 4, track.title, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 5, track.artist, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 6, track.platform, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(stmt, 7, deltaMillis)
        sqlite3_bind_int(stmt, 8, Int32(playIncrement))
        sqlite3_step(stmt)
    }

    func fetch16WeekHeatmap() -> [ListeningDayBucket] {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = "SELECT day, SUM(millis), SUM(plays) FROM listening GROUP BY day ORDER BY day DESC LIMIT 112;"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        var rows: [ListeningDayBucket] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let day = String(cString: sqlite3_column_text(stmt, 0))
            let ms = sqlite3_column_int64(stmt, 1)
            let plays = Int(sqlite3_column_int(stmt, 2))
            rows.append(ListeningDayBucket(day: day, totalMillis: ms, totalPlays: plays))
        }
        return rows
    }

    func fetchHourlyDistribution() -> [HourlyBucket] {
        ensureOpen()
        var buckets = (0..<24).map { HourlyBucket(hour: $0, totalMillis: 0) }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT hour, SUM(millis) FROM listening GROUP BY hour;", -1, &stmt, nil) == SQLITE_OK else {
            return buckets
        }
        while sqlite3_step(stmt) == SQLITE_ROW {
            let h = Int(sqlite3_column_int(stmt, 0))
            if (0..<24).contains(h) {
                buckets[h].totalMillis = sqlite3_column_int64(stmt, 1)
            }
        }
        return buckets
    }

    func fetchTotals() -> (millis: Int64, plays: Int, uniqueSongs: Int) {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT COALESCE(SUM(millis),0), COALESCE(SUM(plays),0), COUNT(DISTINCT track_key) FROM listening;", -1, &stmt, nil) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_ROW else { return (0, 0, 0) }
        return (sqlite3_column_int64(stmt, 0), Int(sqlite3_column_int(stmt, 1)), Int(sqlite3_column_int(stmt, 2)))
    }

    // MARK: - Preferred Sources & Scripts
    func savePreferredSource(_ entry: PreferredSourceEntry) {
        ensureOpen()
        guard let data = try? encoder.encode(entry.preferredTrack), let json = String(data: data, encoding: .utf8) else { return }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = "INSERT OR REPLACE INTO preferred_sources(original_key, preferred_source_id, preferred_track_json, updated_at) VALUES(?,?,?,?);"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, entry.originalKey, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, entry.preferredSourceID, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 3, json, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(stmt, 4, entry.updatedAt)
        sqlite3_step(stmt)
    }

    func fetchPreferredSources() -> [PreferredSourceEntry] {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT original_key, preferred_source_id, preferred_track_json, updated_at FROM preferred_sources;", -1, &stmt, nil) == SQLITE_OK else { return [] }
        var items: [PreferredSourceEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let key = String(cString: sqlite3_column_text(stmt, 0))
            let sid = String(cString: sqlite3_column_text(stmt, 1))
            let json = String(cString: sqlite3_column_text(stmt, 2))
            let ts = sqlite3_column_int64(stmt, 3)
            if let data = json.data(using: .utf8), let track = try? decoder.decode(Track.self, from: data) {
                items.append(PreferredSourceEntry(originalKey: key, preferredSourceID: sid, preferredTrack: track, updatedAt: ts))
            }
        }
        return items
    }

    func fetchSourceScripts() -> [SourceScript] {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT payload FROM source_scripts;", -1, &stmt, nil) == SQLITE_OK else { return [] }
        var items: [SourceScript] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 0),
               let data = String(cStr: cStr).data(using: .utf8),
               let script = try? decoder.decode(SourceScript.self, from: data) {
                items.append(script)
            }
        }
        return items
    }

    func saveSourceScript(_ script: SourceScript) {
        ensureOpen()
        guard let data = try? encoder.encode(script), let json = String(data: data, encoding: .utf8) else { return }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO source_scripts(script_id, payload) VALUES(?,?);", -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, script.id, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, json, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }

    func deleteSourceScript(id: String) {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "DELETE FROM source_scripts WHERE script_id=?;", -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }

    // MARK: - Backup Snapshot Export & Atomic Restore
    func exportBackupPayload() -> BackupPayloadV3 {
        ensureOpen()
        let playlists = fetchPlaylists()
        var songMap: [String: [Track]] = [:]
        for pl in playlists {
            songMap[pl.id] = fetchSongs(playlistID: pl.id)
        }
        var listeningRows: [ListeningRecordRow] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT day, hour, track_key, title, artist, platform, millis, plays FROM listening;", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                listeningRows.append(
                    ListeningRecordRow(
                        day: String(cString: sqlite3_column_text(stmt, 0)),
                        hour: Int(sqlite3_column_int(stmt, 1)),
                        trackKey: String(cString: sqlite3_column_text(stmt, 2)),
                        title: String(cString: sqlite3_column_text(stmt, 3)),
                        artist: String(cString: sqlite3_column_text(stmt, 4)),
                        platform: String(cString: sqlite3_column_text(stmt, 5)),
                        millis: sqlite3_column_int64(stmt, 6),
                        plays: Int(sqlite3_column_int(stmt, 7))
                    )
                )
            }
        }
        sqlite3_finalize(stmt)

        return BackupPayloadV3(
            version: 3,
            exportedAtMs: Int64(Date().timeIntervalSince1970 * 1000),
            deviceDigest: "ios26-native",
            playlists: playlists,
            playlistSongs: songMap,
            preferredSources: fetchPreferredSources(),
            listeningRows: listeningRows
        )
    }

    func restoreBackupPayload(_ payload: BackupPayloadV3) {
        ensureOpen()
        execute("BEGIN IMMEDIATE TRANSACTION;")
        execute("DELETE FROM songs; DELETE FROM playlists; DELETE FROM listening; DELETE FROM preferred_sources;")
        for pl in payload.playlists {
            upsertPlaylistSync(pl)
            if let songs = payload.playlistSongs[pl.id] {
                for (ord, t) in songs.enumerated() {
                    upsertSongSync(playlistID: pl.id, ordinal: ord, track: t)
                }
            }
        }
        for row in payload.listeningRows {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO listening(day, hour, track_key, title, artist, platform, millis, plays) VALUES(?,?,?,?,?,?,?,?);", -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, row.day, -1, SQLITE_TRANSIENT)
                sqlite3_bind_int(stmt, 2, Int32(row.hour))
                sqlite3_bind_text(stmt, 3, row.trackKey, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 4, row.title, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 5, row.artist, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 6, row.platform, -1, SQLITE_TRANSIENT)
                sqlite3_bind_int64(stmt, 7, row.millis)
                sqlite3_bind_int(stmt, 8, Int32(row.plays))
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
        execute("COMMIT;")
        for pref in payload.preferredSources {
            savePreferredSource(pref)
        }
        RuntimeLog.shared.info("已事务原子恢复备份：歌单 \(payload.playlists.count) 个")
    }
}

private extension String {
    init(cStr ptr: UnsafePointer<UInt8>) {
        self = String(cString: ptr)
    }
}

enum DemoSeedTracks {
    static let all: [Track] = [
        Track(
            id: "demo_stardrift",
            title: "星潮回响 · Stardrift",
            artist: "林汐 Luna",
            album: "液态纪元",
            durationMs: 215_000,
            platform: "LOCAL",
            sourceID: "builtin_demo",
            sourceLabel: "内置无损示范",
            quality: .lossless,
            streamURL: nil,
            coverURL: nil,
            localBookmarkData: nil,
            paletteHex: ["#162447", "#3F2E56", "#8ECAE6"],
            inlineLyrics: """
            [00:00.00]当夜色落在玻璃的边缘
            [00:05.00]女: 微光把频率折叠成星弦
            [00:10.00]男: 每一次呼吸都在声场蔓延
            [00:16.00]合: 听见宇宙的长音回旋
            [00:23.00]穿过十二万赫兹温柔的瞬间
            [00:38.00]把所有珍藏写进同一片晴天
            """
        ),
        Track(
            id: "demo_vinyl",
            title: "黑胶雨夜 · Midnight Vinyl",
            artist: "周予墨",
            album: "旧唱片 1998",
            durationMs: 198_000,
            platform: "Navidrome",
            sourceID: "builtin_demo",
            sourceLabel: "内置无损示范",
            quality: .master,
            streamURL: nil,
            coverURL: nil,
            localBookmarkData: nil,
            paletteHex: ["#231712", "#5C3A21", "#E09F5A"],
            inlineLyrics: """
            [00:00.00]唱针落在三十二转的梦
            [00:06.00]沙沙底噪比霓虹更从容
            [00:13.00]城市在窗外缓慢地失重
            [00:20.00]只剩这首老歌还在跳动
            """
        ),
        Track(
            id: "demo_miside",
            title: "重力糖果",
            artist: "Airi & Kaito",
            album: "像素坠落物语",
            durationMs: 184_000,
            platform: "LX",
            sourceID: "builtin_demo",
            sourceLabel: "内置无损示范",
            quality: .high,
            streamURL: nil,
            coverURL: nil,
            localBookmarkData: nil,
            paletteHex: ["#2B2440", "#5F466E", "#E2A3B7"],
            inlineLyrics: """
            [00:00.00]倒数三秒 像素从云端坠落
            [00:05.00]每个音节 都弹起快乐轮廓
            [00:11.00]别怕节奏 把安静彻底打破
            [00:17.00]一起跳进 彩色节拍的漩涡
            """
        ),
        Track(
            id: "demo_coast",
            title: "晴空与蓝鲸",
            artist: "陈屿",
            album: "海岸线手记",
            durationMs: 242_000,
            platform: "WebDAV",
            sourceID: "builtin_demo",
            sourceLabel: "内置无损示范",
            quality: .hires,
            streamURL: nil,
            coverURL: nil,
            localBookmarkData: nil,
            paletteHex: ["#0F2D3C", "#23596B", "#90C2D8"],
            inlineLyrics: """
            [00:00.00]海风翻阅未寄出的明信片
            [00:07.00]蓝鲸跃出水平面的那一瞬间
            [00:14.00]所有遗憾都融化成浅蓝色的盐
            """
        )
    ]
}
