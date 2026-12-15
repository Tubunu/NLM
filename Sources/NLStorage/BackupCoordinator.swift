import CryptoKit
import Foundation

enum BackupError: LocalizedError {
    case exceeds32MiB
    case invalidFormat
    case checkpointPending

    var errorDescription: String? {
        switch self {
        case .exceeds32MiB: return "备份超过 32 MiB 上限，旧版本已保留"
        case .invalidFormat: return "不支持的备份格式或版本"
        case .checkpointPending: return "检测到上次恢复未完成，请先处理恢复检查点"
        }
    }
}

actor BackupCoordinator {
    static let shared = BackupCoordinator()
    private let maxBytes = 32 * 1024 * 1024

    private var backupDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("NLmusicBackups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var journalURL: URL { backupDirectory.appendingPathComponent("restore_journal.json") }
    private var checkpointURL: URL { backupDirectory.appendingPathComponent("restore_checkpoint.json") }

    func hasPendingRestoreJournal() -> Bool {
        FileManager.default.fileExists(atPath: journalURL.path)
    }

    func createBackupFile() async throws -> URL {
        let payload = await LibraryDatabase.shared.exportBackupPayload()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(payload)
        guard data.count <= maxBytes else { throw BackupError.exceeds32MiB }

        let digestHex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let crc8 = String(digestHex.prefix(8))
        let fileName = "NLmusic-\(payload.exportedAtMs)-ios260000000-\(digestHex)-\(crc8).json"
        let url = backupDirectory.appendingPathComponent(fileName)
        try data.write(to: url, options: .atomic)
        RuntimeLog.shared.info("已创建版本化备份: \(fileName)")
        return url
    }

    func listBackupFiles() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls
            .filter { $0.lastPathComponent.hasPrefix("NLmusic-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    func restore(from url: URL) async throws {
        let data = try Data(contentsOf: url)
        guard data.count <= maxBytes else { throw BackupError.exceeds32MiB }
        let payload = try JSONDecoder().decode(BackupPayloadV3.self, from: data)
        guard payload.version >= 1 else { throw BackupError.invalidFormat }

        // Save pre-restore checkpoint
        let checkpoint = await LibraryDatabase.shared.exportBackupPayload()
        let cpData = try JSONEncoder().encode(checkpoint)
        try cpData.write(to: checkpointURL, options: .atomic)
        try Data("applying".utf8).write(to: journalURL, options: .atomic)

        await LibraryDatabase.shared.restoreBackupPayload(payload)
        try? FileManager.default.removeItem(at: journalURL)
        try? FileManager.default.removeItem(at: checkpointURL)
    }

    func rollbackToCheckpoint() async throws {
        let cpData = try Data(contentsOf: checkpointURL)
        let checkpoint = try JSONDecoder().decode(BackupPayloadV3.self, from: cpData)
        await LibraryDatabase.shared.restoreBackupPayload(checkpoint)
        try? FileManager.default.removeItem(at: journalURL)
        try? FileManager.default.removeItem(at: checkpointURL)
        RuntimeLog.shared.info("已从恢复前检查点回退数据")
    }

    func abandonPendingJournal() {
        try? FileManager.default.removeItem(at: journalURL)
        try? FileManager.default.removeItem(at: checkpointURL)
    }

    func storageBreakdownBytes() -> (audioCache: Int64, artworkCache: Int64, backups: Int64) {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return (
            folderSize(docs.appendingPathComponent("Downloads")),
            folderSize(caches),
            folderSize(backupDirectory)
        )
    }

    func clearTemporaryCaches() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        let items = (try? FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil)) ?? []
        for item in items {
            try? FileManager.default.removeItem(at: item)
        }
        RuntimeLog.shared.info("已清理应用临时缓存")
    }

    private func folderSize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            total += Int64((try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}
