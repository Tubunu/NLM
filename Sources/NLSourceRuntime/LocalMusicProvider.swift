import AVFoundation
import Foundation

final class LocalMusicProvider: MusicSourceProvider, @unchecked Sendable {
    let id = "s_local"
    let displayName = "本地音频库"
    let capabilities: SourceCapabilities = [.search, .resolveURL, .lyrics]

    private let supportedExtensions: Set<String> = ["mp3", "flac", "m4a", "aac", "wav", "aiff", "alac"]
    private let maxTracks = 10_000

    func scanFolder(url: URL) async -> [Track] {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return []
        }
        let fileURLs = (enumerator.allObjects as? [URL]) ?? []

        var scanned: [Track] = []
        for fileURL in fileURLs {
            if scanned.count >= maxTracks { break }
            guard supportedExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
            scanned.append(await buildTrack(from: fileURL))
        }
        RuntimeLog.shared.info("本地扫描完成：新增 \(scanned.count) 首音频")
        return scanned
    }

    func importSingleFiles(_ urls: [URL]) async -> [Track] {
        var imported: [Track] = []
        for fileURL in urls {
            let accessed = fileURL.startAccessingSecurityScopedResource()
            defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }
            guard supportedExtensions.contains(fileURL.pathExtension.lowercased()) else { continue }
            imported.append(await buildTrack(from: fileURL))
        }
        RuntimeLog.shared.info("导入本地单曲完成：新增 \(imported.count) 首音频")
        return imported
    }

    private func buildTrack(from fileURL: URL) async -> Track {
        let bookmark = try? fileURL.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        let asset = AVURLAsset(url: fileURL)
        let duration = (try? await asset.load(.duration).seconds) ?? 180
        let metadata = (try? await asset.load(.commonMetadata)) ?? []

        var title = fileURL.deletingPathExtension().lastPathComponent
        var artist = "未知歌手"
        var album = "本地音乐"
        for item in metadata {
            guard let key = item.commonKey else { continue }
            if key == .commonKeyTitle, let val = try? await item.load(.stringValue), !val.isEmpty { title = val }
            if key == .commonKeyArtist, let val = try? await item.load(.stringValue), !val.isEmpty { artist = val }
            if key == .commonKeyAlbumName, let val = try? await item.load(.stringValue), !val.isEmpty { album = val }
        }

        let sidecarLRC = fileURL.deletingPathExtension().appendingPathExtension("lrc")
        let lrcText = try? String(contentsOf: sidecarLRC, encoding: .utf8)

        return Track(
            id: fileURL.lastPathComponent,
            title: title,
            artist: artist,
            album: album,
            durationMs: Int(max(1, duration) * 1000),
            platform: "LOCAL",
            sourceID: id,
            sourceLabel: displayName,
            quality: fileURL.pathExtension.lowercased() == "flac" ? .lossless : .high,
            streamURL: fileURL.absoluteString,
            coverURL: nil,
            localBookmarkData: bookmark,
            paletteHex: ["#162447", "#3F2E56", "#8ECAE6"],
            inlineLyrics: lrcText
        )
    }

    func searchTracks(query: String, limit: Int) async throws -> [Track] {
        let localSongs = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.localPlaylistID)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = q.isEmpty ? localSongs : localSongs.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
        }
        return Array(filtered.prefix(limit))
    }

    func resolveAudioURL(track: Track, quality: AudioQuality) async throws -> ResolvedAudioStream? {
        if let relPath = await LibraryDatabase.shared.fetchDownloadedTrackPath(songKey: track.songKey) {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let dlFile = docs.appendingPathComponent("Downloads").appendingPathComponent(relPath)
            if FileManager.default.fileExists(atPath: dlFile.path) {
                return ResolvedAudioStream(
                    url: dlFile,
                    quality: track.quality,
                    sourceID: "offline_download",
                    sourceLabel: "离线缓存 · 本地",
                    isPreview: false,
                    verifiedDurationSec: track.durationSeconds
                )
            }
        }
        if let data = track.localBookmarkData {
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
               FileManager.default.fileExists(atPath: resolved.path) {
                return ResolvedAudioStream(
                    url: resolved,
                    quality: track.quality,
                    sourceID: id,
                    sourceLabel: displayName,
                    isPreview: false,
                    verifiedDurationSec: track.durationSeconds
                )
            }
        }
        if let raw = track.streamURL, raw.hasPrefix("file://"), let fileURL = URL(string: raw), FileManager.default.fileExists(atPath: fileURL.path) {
            return ResolvedAudioStream(url: fileURL, quality: track.quality, sourceID: id, sourceLabel: displayName, isPreview: false, verifiedDurationSec: track.durationSeconds)
        }
        return nil
    }

    func fetchLyrics(track: Track) async throws -> String? {
        track.inlineLyrics
    }
}
