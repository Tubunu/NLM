import Foundation
import Observation

@MainActor
@Observable
final class DownloadManager {
    static let shared = DownloadManager()

    var tasks: [DownloadTask] = []

    private var activeDownloadTasks: [String: URLSessionDownloadTask] = [:]
    private let delegateProxy = DownloadSessionProxy()
    private var session: URLSession?

    var downloadsDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        self.session = URLSession(configuration: cfg, delegate: delegateProxy, delegateQueue: nil)
        Task {
            let saved = await LibraryDatabase.shared.fetchDownloadTasks()
            if !saved.isEmpty {
                self.tasks = saved
            }
        }
    }

    func enqueue(track: Track, resolvedURL: URL, quality: AudioQuality, lyrics: String?, headers: [String: String] = [:]) {
        let taskID = UUID().uuidString
        let task = DownloadTask(
            id: taskID,
            trackKey: track.songKey,
            title: track.title,
            artist: track.artist,
            album: track.album,
            requestedQuality: quality,
            actualQuality: quality,
            status: .downloading,
            progress: 0.02,
            localRelativePath: nil,
            errorMessage: nil,
            createdAt: Int64(Date().timeIntervalSince1970 * 1000),
            resolvedURLString: resolvedURL.absoluteString,
            trackSnapshot: track
        )
        tasks.insert(task, at: 0)
        Task { await LibraryDatabase.shared.saveDownloadTask(task) }

        startDownload(taskID: taskID, track: track, url: resolvedURL, quality: quality, lyrics: lyrics, headers: headers)
    }

    func enqueueBatch(tracks: [Track], expectedQuality: AudioQuality) {
        Task {
            for track in tracks {
                if let resolved = await SourceOrchestrator.shared.resolvePlayableStream(for: track, expectedQuality: expectedQuality) {
                    enqueue(track: track, resolvedURL: resolved.url, quality: resolved.quality, lyrics: track.inlineLyrics, headers: resolved.httpHeaders)
                }
            }
        }
    }

    func cancelTask(id: String) {
        activeDownloadTasks[id]?.cancel()
        activeDownloadTasks.removeValue(forKey: id)
        updateTask(id: id) {
            $0.status = .failed
            $0.errorMessage = "已取消"
        }
    }

    func retryTask(id: String) {
        guard let existing = tasks.first(where: { $0.id == id }),
              let raw = existing.resolvedURLString,
              let url = URL(string: raw),
              let snap = existing.trackSnapshot else { return }
        updateTask(id: id) {
            $0.status = .downloading
            $0.progress = 0.02
            $0.errorMessage = nil
        }
        startDownload(taskID: id, track: snap, url: url, quality: existing.requestedQuality, lyrics: snap.inlineLyrics, headers: CloudCatalogSearchService.defaultPlaybackHeaders(for: snap.platform))
    }

    func deleteDownloadedTask(id: String) {
        activeDownloadTasks[id]?.cancel()
        activeDownloadTasks.removeValue(forKey: id)
        if let existing = tasks.first(where: { $0.id == id }) {
            if let rel = existing.localRelativePath {
                let fileURL = downloadsDir.appendingPathComponent(rel)
                try? FileManager.default.removeItem(at: fileURL)
                try? FileManager.default.removeItem(at: fileURL.deletingPathExtension().appendingPathExtension("lrc"))
            }
            Task {
                await LibraryDatabase.shared.removeDownloadedTrackPath(songKey: existing.trackKey)
                await LibraryDatabase.shared.deleteDownloadTask(id: id)
            }
        }
        tasks.removeAll { $0.id == id }
    }

    private func startDownload(
        taskID: String,
        track: Track,
        url: URL,
        quality: AudioQuality,
        lyrics: String?,
        headers: [String: String]
    ) {
        guard let session else { return }
        let namingTemplate = AppPreferences.shared.downloadNamingTemplate
        let shouldWriteLyrics = AppPreferences.shared.embedLyricsOnDownload
        var req = URLRequest(url: url, timeoutInterval: 30)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }

        delegateProxy.register(taskID: taskID, onProgress: { [weak self] frac in
            Task { @MainActor in
                self?.updateTask(id: taskID) { $0.progress = max(0.02, min(0.85, frac * 0.85)) }
            }
        }, onFinish: { [weak self] tempURL, response, error in
            guard let self else { return }
            if let error {
                Task { @MainActor in
                    self.activeDownloadTasks.removeValue(forKey: taskID)
                    self.updateTask(id: taskID) {
                        $0.status = .failed
                        $0.errorMessage = error.localizedDescription
                    }
                    RuntimeLog.shared.error("下载失败 \(track.title): \(error.localizedDescription)")
                }
                return
            }
            guard let tempURL else { return }

            let ext = (response as? HTTPURLResponse)?.mimeType?.contains("flac") == true ? "flac" : (url.pathExtension.isEmpty ? "mp3" : url.pathExtension)
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let dlDir = docs.appendingPathComponent("Downloads", isDirectory: true)
            try? FileManager.default.createDirectory(at: dlDir, withIntermediateDirectories: true)

            do {
                let attrs = try? FileManager.default.attributesOfItem(atPath: tempURL.path)
                let bytes = (attrs?[.size] as? Int64) ?? 0
                let baseName = Self.formatFilename(
                    template: namingTemplate,
                    track: track,
                    quality: quality
                )
                let fileName = "\(baseName)_\(track.id).\(ext)"
                let destURL = dlDir.appendingPathComponent(fileName)
                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: tempURL, to: destURL)

                if shouldWriteLyrics, let lyrics, !lyrics.isEmpty {
                    let lrcURL = destURL.deletingPathExtension().appendingPathExtension("lrc")
                    try? lyrics.write(to: lrcURL, atomically: true, encoding: .utf8)
                }

                Task { @MainActor in
                    self.activeDownloadTasks.removeValue(forKey: taskID)
                    AppPreferences.shared.recordNetworkBytes(bytes, isCellular: AudioPlaybackCoordinator.shared.isOnCellularNetwork)
                    self.updateTask(id: taskID) {
                        $0.status = .completed
                        $0.progress = 1.0
                        $0.localRelativePath = fileName
                    }
                    await LibraryDatabase.shared.saveDownloadedTrackPath(songKey: track.songKey, relativePath: fileName)
                    var localCopy = track
                    localCopy.sourceLabel = "离线已下载"
                    localCopy.quality = quality
                    await LibraryDatabase.shared.addSong(localCopy, to: LibraryDatabase.localPlaylistID)
                    RuntimeLog.shared.info("下载完成并入库: \(fileName)")
                }
            } catch {
                Task { @MainActor in
                    self.updateTask(id: taskID) {
                        $0.status = .failed
                        $0.errorMessage = error.localizedDescription
                    }
                }
            }
        })

        let dlTask = session.downloadTask(with: req)
        dlTask.taskDescription = taskID
        activeDownloadTasks[taskID] = dlTask
        dlTask.resume()
    }

    private func updateTask(id: String, mutate: (inout DownloadTask) -> Void) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }) else { return }
        mutate(&tasks[idx])
        let updated = tasks[idx]
        Task { await LibraryDatabase.shared.saveDownloadTask(updated) }
    }

    nonisolated static func formatFilename(template: String, track: Track, quality: AudioQuality) -> String {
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

private final class DownloadSessionProxy: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var progressHandlers: [String: @Sendable (Double) -> Void] = [:]
    private var finishHandlers: [String: @Sendable (URL?, URLResponse?, Error?) -> Void] = [:]
    private var activeTempErrors: [String: URL?] = [:]

    func register(
        taskID: String,
        onProgress: @escaping @Sendable (Double) -> Void,
        onFinish: @escaping @Sendable (URL?, URLResponse?, Error?) -> Void
    ) {
        lock.lock()
        progressHandlers[taskID] = onProgress
        finishHandlers[taskID] = onFinish
        lock.unlock()
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0, let tid = downloadTask.taskDescription else { return }
        let frac = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        lock.lock()
        let cb = progressHandlers[tid]
        lock.unlock()
        cb?(frac)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let tid = downloadTask.taskDescription else { return }
        let safeCopy = FileManager.default.temporaryDirectory.appendingPathComponent("dl_\(tid).tmp")
        try? FileManager.default.removeItem(at: safeCopy)
        try? FileManager.default.copyItem(at: location, to: safeCopy)
        lock.lock()
        activeTempErrors[tid] = safeCopy
        let finish = finishHandlers[tid]
        progressHandlers.removeValue(forKey: tid)
        finishHandlers.removeValue(forKey: tid)
        lock.unlock()
        finish?(safeCopy, downloadTask.response, nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let tid = task.taskDescription else { return }
        lock.lock()
        let finish = finishHandlers[tid]
        progressHandlers.removeValue(forKey: tid)
        finishHandlers.removeValue(forKey: tid)
        lock.unlock()
        finish?(nil, task.response, error)
    }
}
