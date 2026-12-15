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
        CREATE TABLE IF NOT EXISTS downloaded_files(
            song_key TEXT PRIMARY KEY,
            relative_path TEXT NOT NULL
        );
        """
        execute(sql)
        purgeLegacyDemoDataSync()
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

    private func purgeLegacyDemoDataSync() {
        execute("""
        DELETE FROM songs WHERE song_key LIKE '%:demo_%' OR source_id = 'builtin_demo';
        DELETE FROM playlists WHERE id IN ('pl_demo_hires', 'pl_demo_spatial');
        DELETE FROM listening WHERE track_key LIKE '%:demo_%';
        """)
    }

    private func seedDefaultsIfNeeded() {
        let existingIDsSql = "SELECT id FROM playlists;"
        var existingIDs = Set<String>()
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, existingIDsSql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let ptr = sqlite3_column_text(stmt, 0) {
                    existingIDs.insert(String(cString: ptr))
                }
            }
        }
        sqlite3_finalize(stmt)

        let defaults: [Playlist] = [
            Playlist(id: Self.favoritesPlaylistID, name: "我喜欢的音乐", platform: "LOCAL", coverURL: ""),
            Playlist(id: Self.auditionPlaylistID, name: "试听列表", platform: "LOCAL", coverURL: ""),
            Playlist(id: Self.localPlaylistID, name: "本地音乐", platform: "LOCAL", coverURL: "")
        ]
        for pl in defaults where !existingIDs.contains(pl.id) {
            upsertPlaylistSync(pl)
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

    func renamePlaylist(id: String, newName: String) {
        ensureOpen()
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "UPDATE playlists SET name=? WHERE id=?;", -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, clean, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, id, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }

    func deduplicatePlaylist(playlistID: String) -> Int {
        let current = fetchSongs(playlistID: playlistID)
        var seen: Set<String> = []
        var removed = 0
        for t in current {
            let key = "\(t.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))::\(t.artist.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))"
            if seen.contains(key) {
                removeSong(songKey: t.songKey, from: playlistID)
                removed += 1
            } else {
                seen.insert(key)
            }
        }
        return removed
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
        fetchTotals(days: nil)
    }

    func fetchTotals(days: Int?) -> (millis: Int64, plays: Int, uniqueSongs: Int) {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        if let days {
            let startDay = dayString(daysAgo: max(0, days - 1))
            let sql = "SELECT COALESCE(SUM(millis),0), COALESCE(SUM(plays),0), COUNT(DISTINCT track_key) FROM listening WHERE day >= ?;"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return (0, 0, 0) }
            sqlite3_bind_text(stmt, 1, startDay, -1, SQLITE_TRANSIENT)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return (0, 0, 0) }
            return (sqlite3_column_int64(stmt, 0), Int(sqlite3_column_int(stmt, 1)), Int(sqlite3_column_int(stmt, 2)))
        } else {
            guard sqlite3_prepare_v2(db, "SELECT COALESCE(SUM(millis),0), COALESCE(SUM(plays),0), COUNT(DISTINCT track_key) FROM listening;", -1, &stmt, nil) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_ROW else { return (0, 0, 0) }
            return (sqlite3_column_int64(stmt, 0), Int(sqlite3_column_int(stmt, 1)), Int(sqlite3_column_int(stmt, 2)))
        }
    }

    func fetchTopSongs(days: Int?, limit: Int = 20) -> [TopSongStat] {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql: String
        if days != nil {
            sql = """
            SELECT track_key, MAX(title), MAX(artist), MAX(platform), SUM(millis) AS ms, SUM(plays) AS ps
            FROM listening WHERE day >= ?
            GROUP BY track_key ORDER BY ms DESC, ps DESC LIMIT ?;
            """
        } else {
            sql = """
            SELECT track_key, MAX(title), MAX(artist), MAX(platform), SUM(millis) AS ms, SUM(plays) AS ps
            FROM listening
            GROUP BY track_key ORDER BY ms DESC, ps DESC LIMIT ?;
            """
        }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        if let days {
            sqlite3_bind_text(stmt, 1, dayString(daysAgo: max(0, days - 1)), -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 2, Int32(limit))
        } else {
            sqlite3_bind_int(stmt, 1, Int32(limit))
        }
        var out: [TopSongStat] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(TopSongStat(
                trackKey: String(cString: sqlite3_column_text(stmt, 0)),
                title: String(cString: sqlite3_column_text(stmt, 1)),
                artist: String(cString: sqlite3_column_text(stmt, 2)),
                platform: String(cString: sqlite3_column_text(stmt, 3)),
                totalMillis: sqlite3_column_int64(stmt, 4),
                totalPlays: Int(sqlite3_column_int(stmt, 5))
            ))
        }
        return out
    }

    func fetchDayDetails(day: String) -> [TopSongStat] {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = """
        SELECT track_key, MAX(title), MAX(artist), MAX(platform), SUM(millis) AS ms, SUM(plays) AS ps
        FROM listening WHERE day = ?
        GROUP BY track_key ORDER BY ms DESC, ps DESC LIMIT 30;
        """
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_text(stmt, 1, day, -1, SQLITE_TRANSIENT)
        var out: [TopSongStat] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(TopSongStat(
                trackKey: String(cString: sqlite3_column_text(stmt, 0)),
                title: String(cString: sqlite3_column_text(stmt, 1)),
                artist: String(cString: sqlite3_column_text(stmt, 2)),
                platform: String(cString: sqlite3_column_text(stmt, 3)),
                totalMillis: sqlite3_column_int64(stmt, 4),
                totalPlays: Int(sqlite3_column_int(stmt, 5))
            ))
        }
        return out
    }

    func fetchListeningStreakDays() -> Int {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT DISTINCT day FROM listening ORDER BY day DESC LIMIT 365;", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        var daysSet: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            daysSet.insert(String(cString: sqlite3_column_text(stmt, 0)))
        }
        guard !daysSet.isEmpty else { return 0 }
        var offset = daysSet.contains(dayString(daysAgo: 0)) ? 0 : (daysSet.contains(dayString(daysAgo: 1)) ? 1 : -1)
        guard offset >= 0 else { return 0 }
        var streak = 0
        while daysSet.contains(dayString(daysAgo: offset)) {
            streak += 1
            offset += 1
        }
        return streak
    }

    private func dayString(daysAgo: Int) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date()) ?? Date()
        return fmt.string(from: date)
    }

    // MARK: - Downloads Persistence
    func saveDownloadedTrackPath(songKey: String, relativePath: String) {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO downloaded_files(song_key, relative_path) VALUES(?,?);", -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, songKey, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, relativePath, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }

    func fetchDownloadedTrackPath(songKey: String) -> String? {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT relative_path FROM downloaded_files WHERE song_key=? LIMIT 1;", -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(stmt, 1, songKey, -1, SQLITE_TRANSIENT)
        guard sqlite3_step(stmt) == SQLITE_ROW, let cStr = sqlite3_column_text(stmt, 0) else { return nil }
        return String(cString: cStr)
    }

    func removeDownloadedTrackPath(songKey: String) {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "DELETE FROM downloaded_files WHERE song_key=?;", -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, songKey, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
    }

    func saveDownloadTask(_ task: DownloadTask) {
        ensureOpen()
        guard let data = try? encoder.encode(task), let json = String(data: data, encoding: .utf8) else { return }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO download_tasks(task_id, payload, created_at) VALUES(?,?,?);", -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, task.id, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(stmt, 2, json, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(stmt, 3, task.createdAt)
        sqlite3_step(stmt)
    }

    func fetchDownloadTasks() -> [DownloadTask] {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT payload FROM download_tasks ORDER BY created_at DESC LIMIT 200;", -1, &stmt, nil) == SQLITE_OK else { return [] }
        var list: [DownloadTask] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 0),
               let data = String(cString: cStr).data(using: .utf8),
               let t = try? decoder.decode(DownloadTask.self, from: data) {
                list.append(t)
            }
        }
        return list
    }

    func deleteDownloadTask(id: String) {
        ensureOpen()
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "DELETE FROM download_tasks WHERE task_id=?;", -1, &stmt, nil) == SQLITE_OK else { return }
        sqlite3_bind_text(stmt, 1, id, -1, SQLITE_TRANSIENT)
        sqlite3_step(stmt)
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
