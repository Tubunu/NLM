import Foundation
import Observation

@MainActor
@Observable
final class DownloadManager {
    static let shared = DownloadManager()

    var tasks: [DownloadTask] = []

    private var downloadsDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {}

    func enqueue(track: Track, resolvedURL: URL, quality: AudioQuality, lyrics: String?) {
        let taskID = UUID().uuidString
        var task = DownloadTask(
            id: taskID,
            trackKey: track.songKey,
            title: track.title,
            artist: track.artist,
            album: track.album,
            requestedQuality: quality,
            actualQuality: quality,
            status: .downloading,
            progress: 0.05,
            localRelativePath: nil,
            errorMessage: nil,
            createdAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
        tasks.insert(task, at: 0)

        Task {
            do {
                let (tempURL, response) = try await URLSession.shared.download(from: resolvedURL)
                let ext = (response as? HTTPURLResponse)?.mimeType?.contains("flac") == true ? "flac" : (resolvedURL.pathExtension.isEmpty ? "mp3" : resolvedURL.pathExtension)
                let fileName = Self.formatFilename(
                    template: AppPreferences.shared.downloadNamingTemplate,
                    track: track,
                    quality: quality
                ) + ".\(ext)"
                let destURL = downloadsDir.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: tempURL, to: destURL)

                updateTask(id: taskID) {
                    $0.status = .tagging
                    $0.progress = 0.85
                }

                if AppPreferences.shared.embedLyricsOnDownload, let lyrics, !lyrics.isEmpty {
                    let lrcURL = destURL.deletingPathExtension().appendingPathExtension("lrc")
                    try? lyrics.write(to: lrcURL, atomically: true, encoding: .utf8)
                }

                updateTask(id: taskID) {
                    $0.status = .completed
                    $0.progress = 1.0
                    $0.localRelativePath = fileName
                }
                RuntimeLog.shared.info("下载完成并写入元数据: \(fileName)")
            } catch {
                updateTask(id: taskID) {
                    $0.status = .failed
                    $0.errorMessage = error.localizedDescription
                }
                RuntimeLog.shared.error("下载失败 \(track.title): \(error.localizedDescription)")
            }
        }
    }

    private func updateTask(id: String, mutate: (inout DownloadTask) -> Void) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        mutate(&tasks[idx])
    }

    static func formatFilename(template: String, track: Track, quality: AudioQuality) -> String {
        let unsafe = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let clean: (String) -> String = { $0.components(separatedBy: unsafe).joined(separator: "_") }
        return template
            .replacingOccurrences(of: "{name}", with: clean(track.title))
            .replacingOccurrences(of: "{singer}", with: clean(track.artist))
            .replacingOccurrences(of: "{album}", with: clean(track.album))
            .replacingOccurrences(of: "{source}", with: clean(track.platform))
            .replacingOccurrences(of: "{id}", with: clean(track.id))
            .replacingOccurrences(of: "{quality}", with: clean(quality.rawValue))
    }
}
