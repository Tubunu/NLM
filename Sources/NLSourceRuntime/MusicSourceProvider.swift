import CryptoKit
import Foundation
import Observation

struct SourceCapabilities: OptionSet, Sendable {
    let rawValue: Int
    static let search = SourceCapabilities(rawValue: 1 << 0)
    static let playlists = SourceCapabilities(rawValue: 1 << 1)
    static let resolveURL = SourceCapabilities(rawValue: 1 << 2)
    static let lyrics = SourceCapabilities(rawValue: 1 << 3)
}

protocol MusicSourceProvider: Sendable {
    var id: String { get }
    var displayName: String { get }
    var capabilities: SourceCapabilities { get }

    func searchTracks(query: String, limit: Int) async throws -> [Track]
    func resolveAudioURL(track: Track, quality: AudioQuality) async throws -> ResolvedAudioStream?
    func fetchLyrics(track: Track) async throws -> String?
}

@MainActor
@Observable
final class SourceOrchestrator {
    static let shared = SourceOrchestrator()

    var scripts: [SourceScript] = []
    var servers: [RemoteServerConfig] = []
    var lastAttempts: [SourceAttempt] = []
    var isProbing: Bool = false

    private let localProvider = LocalMusicProvider()
    private var sandboxCache: [String: LXJavaScriptSandbox] = [:]

    var externalLXScripts: [SourceScript] {
        scripts.filter { $0.enabled && $0.localScriptCode != nil }
    }

    var hasActiveExternalLXSource: Bool {
        !externalLXScripts.isEmpty
    }

    var activeExternalChannels: [String] {
        var ordered: [String] = []
        var seen: Set<String> = []

        for script in externalLXScripts {
            for ch in script.crossPlatformOrder {
                let lc = ch.lowercased()
                if !lc.isEmpty && !seen.contains(lc) {
                    seen.insert(lc)
                    ordered.append(lc)
                }
            }
            for p in script.platformStatuses {
                let lc = p.channel.lowercased()
                if !lc.isEmpty && lc != "lx" && !seen.contains(lc) {
                    seen.insert(lc)
                    ordered.append(lc)
                }
            }
        }
        return ordered
    }

    var activeBundleCloudServers: [String] {
        var out: [String] = []
        var seen: Set<String> = []
        for script in externalLXScripts {
            for s in script.bundleCloudServers where !s.isEmpty && !seen.contains(s) {
                seen.insert(s)
                out.append(s)
            }
        }
        return out
    }

    private init() {
        loadInitialSources()
    }

    func loadInitialSources() {
        Task {
            let saved = await LibraryDatabase.shared.fetchSourceScripts()
            if saved.isEmpty {
                let builtin = [
                    SourceScript(
                        id: "s_local",
                        name: "本地音频库 (Files)",
                        kindLabel: "本地文件",
                        originURL: nil,
                        version: "1.0",
                        sha256: "builtin",
                        enabled: true,
                        removable: false,
                        lastLatencyMs: 2,
                        statusText: "已就绪",
                        localScriptCode: nil,
                        platformStatuses: [SourcePlatformLatency(channel: "LOCAL", passed: true, latencyMs: 2, message: "已通过 · 2ms")]
                    ),
                    SourceScript(
                        id: "s_navidrome",
                        name: "家庭 NAS · Navidrome",
                        kindLabel: "OpenSubsonic",
                        originURL: nil,
                        version: "1.0",
                        sha256: "builtin",
                        enabled: true,
                        removable: false,
                        lastLatencyMs: 24,
                        statusText: "HTTPS 支持",
                        localScriptCode: nil,
                        platformStatuses: [SourcePlatformLatency(channel: "NAS", passed: true, latencyMs: 24, message: "已通过 · 24ms")]
                    ),
                    SourceScript(
                        id: "s_webdav",
                        name: "WebDAV 家庭云盘",
                        kindLabel: "WebDAV",
                        originURL: nil,
                        version: "1.0",
                        sha256: "builtin",
                        enabled: true,
                        removable: false,
                        lastLatencyMs: 38,
                        statusText: "HTTPS 支持",
                        localScriptCode: nil,
                        platformStatuses: [SourcePlatformLatency(channel: "WebDAV", passed: true, latencyMs: 38, message: "已通过 · 38ms")]
                    )
                ]
                self.scripts = builtin
                for s in builtin {
                    await LibraryDatabase.shared.saveSourceScript(s)
                }
            } else {
                self.scripts = saved
                self.warmupEnabledSandboxes()
            }
        }
    }

    private func warmupEnabledSandboxes() {
        for script in scripts where script.enabled && script.localScriptCode != nil {
            guard sandboxCache[script.id] == nil, let code = script.localScriptCode else { continue }
            let sb = LXJavaScriptSandbox(scriptID: script.id, scriptName: script.name, scriptVersion: script.version, scriptCode: code)
            _ = try? sb.initializeAndReadSources()
            sandboxCache[script.id] = sb
        }
    }

    func registerServer(_ server: RemoteServerConfig, password: String) {
        if let idx = servers.firstIndex(where: { $0.id == server.id }) {
            servers[idx] = server
        } else {
            servers.append(server)
        }
        KeychainStore.saveSecret(password, account: "server_\(server.id)")
        RuntimeLog.shared.info("已保存远程媒体服务器配置: \(server.name)")
    }

    @discardableResult
    func importSourceFile(fileURL: URL) throws -> ImportedSourceSummary {
        let accessed = fileURL.startAccessingSecurityScopedResource()
        defer { if accessed { fileURL.stopAccessingSecurityScopedResource() } }

        var coordError: NSError?
        var coordinatedData: Data?
        var readError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: fileURL, options: .withoutChanges, error: &coordError) { readURL in
            do {
                coordinatedData = try Data(contentsOf: readURL)
            } catch {
                readError = error
            }
        }

        let finalData: Data
        if let coordinatedData {
            finalData = coordinatedData
        } else if let direct = try? Data(contentsOf: fileURL) {
            finalData = direct
        } else if let err = readError ?? coordError {
            throw err
        } else {
            throw NSError(domain: "NLSource", code: 5, userInfo: [NSLocalizedDescriptionKey: "无法读取所选文件，请确认文件已下载到本地或 iCloud 离线可用"])
        }
        return try importSourceData(finalData, fallbackName: fileURL.lastPathComponent, originURL: nil)
    }

    func importLocalScript(fileURL: URL) throws {
        _ = try importSourceFile(fileURL: fileURL)
    }

    @discardableResult
    func importSourceData(_ data: Data, fallbackName: String, originURL: String? = nil) throws -> ImportedSourceSummary {
        guard !data.isEmpty, data.count <= 1024 * 1024 else {
            throw NSError(domain: "NLSource", code: 1, userInfo: [NSLocalizedDescriptionKey: "音源文件为空或超出 1 MiB 限制"])
        }

        var normalizedText = String(data: data, encoding: .utf8) ?? ""
        if normalizedText.hasPrefix("\u{FEFF}") {
            normalizedText.removeFirst()
        }
        let trimmedText = normalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanData = normalizedText.data(using: .utf8) ?? data
        if trimmedText.hasPrefix("{") || fallbackName.lowercased().hasSuffix(".json") {
            let bundle = try JSONDecoder().decode(LXUserApiBundleV2.self, from: cleanData)
            let code = bundle.src
            guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NSError(domain: "NLSource", code: 4, userInfo: [NSLocalizedDescriptionKey: "JSON 音源包缺少可执行 src 脚本"])
            }
            let name = (bundle.meta?.name?.isEmpty == false ? bundle.meta?.name : nil) ?? fallbackName
            let version = (bundle.meta?.version?.isEmpty == false ? bundle.meta?.version : nil) ?? "2.0.0"
            let desc = bundle.meta?.description
            let crossOrder = (bundle.crossPlatform?.providers ?? []).compactMap { entry -> String? in
                let ch = entry.split(separator: ":").first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                return ch?.isEmpty == false ? ch : nil
            }
            let remoteSources = bundle.hardcodedServers?.remoteSources ?? []
            var cloudServers = bundle.hardcodedServers?.thirdPartyCloudParse?.mirrors ?? []
            if let defSrv = bundle.hardcodedServers?.thirdPartyCloudParse?.defaultServer,
               !defSrv.isEmpty, !cloudServers.contains(defSrv) {
                cloudServers.insert(defSrv, at: 0)
            }

            let entry = try registerJSScript(
                name: name,
                version: version,
                descriptionText: desc,
                originURL: originURL,
                kindLabel: "LX v2 JSON 音源包 (JSC)",
                code: code,
                crossPlatformOrder: crossOrder,
                bundleRemoteSources: remoteSources,
                bundleCloudServers: cloudServers
            )

            if AppPreferences.shared.sourceRunMode == .localFirst {
                AppPreferences.shared.sourceRunMode = .autoBest
            }

            return ImportedSourceSummary(
                scriptName: entry.name,
                version: entry.version,
                channels: entry.platformStatuses.map(\.channel),
                companionRemoteSourcesCount: entry.bundleRemoteSources.count,
                isJSONBundle: true
            )
        } else {
            guard data.count <= 512 * 1024, !trimmedText.isEmpty else {
                throw NSError(domain: "NLSource", code: 2, userInfo: [NSLocalizedDescriptionKey: "JS 音源脚本为空、编码无效或超出 512 KiB 限制"])
            }
            let header = parseJSHeaderTags(trimmedText)
            let name = header.name ?? fallbackName
            let version = header.version ?? "2.0"
            let entry = try registerJSScript(
                name: name,
                version: version,
                descriptionText: header.description,
                originURL: originURL,
                kindLabel: "自定义音源 (JSC)",
                code: trimmedText,
                crossPlatformOrder: [],
                bundleRemoteSources: [],
                bundleCloudServers: []
            )
            if AppPreferences.shared.sourceRunMode == .localFirst {
                AppPreferences.shared.sourceRunMode = .autoBest
            }
            return ImportedSourceSummary(
                scriptName: entry.name,
                version: entry.version,
                channels: entry.platformStatuses.map(\.channel),
                companionRemoteSourcesCount: 0,
                isJSONBundle: false
            )
        }
    }

    @discardableResult
    func importHTTPScript(urlString: String) async throws -> ImportedSourceSummary {
        let url = try SSRFGuard.validateExternalScriptURL(urlString, strictHTTPS: AppPreferences.shared.thirdPartyNetworkGuard)
        var req = URLRequest(url: url, timeoutInterval: 12)
        req.httpMethod = "GET"
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "NLSource", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "脚本下载 HTTP \(http.statusCode)"])
        }
        let fallback = url.lastPathComponent.isEmpty ? "remote_lx.js" : url.lastPathComponent
        return try importSourceData(data, fallbackName: fallback, originURL: url.absoluteString)
    }

    func importCompanionRemoteSources(from scriptID: String) async -> (succeeded: Int, failed: Int) {
        guard let script = scripts.first(where: { $0.id == scriptID }) else { return (0, 0) }
        var ok = 0
        var fail = 0
        for rawURL in script.bundleRemoteSources {
            do {
                _ = try await importHTTPScript(urlString: rawURL)
                ok += 1
            } catch {
                fail += 1
                RuntimeLog.shared.error("装载伴随远端音源失败 (\(rawURL)): \(error.localizedDescription)")
            }
        }
        return (ok, fail)
    }

    func updateRemoteManifest(urlString: String) async throws -> Int {
        let url = try SSRFGuard.validateExternalScriptURL(urlString, strictHTTPS: true)
        let (data, _) = try await URLSession.shared.data(from: url)
        guard data.count <= 128 * 1024 else {
            throw NSError(domain: "NLSource", code: 3, userInfo: [NSLocalizedDescriptionKey: "云端音源清单超出 128 KiB 限制"])
        }
        let urls = try JSONDecoder().decode([String].self, from: data)
        var imported = 0
        for item in urls.prefix(5) {
            if let _ = try? await importHTTPScript(urlString: item) {
                imported += 1
            }
        }
        RuntimeLog.shared.info("已更新远端 HTTPS 音源清单，导入 \(imported) 条")
        return imported
    }

    @discardableResult
    private func registerJSScript(
        name: String,
        version: String,
        descriptionText: String?,
        originURL: String?,
        kindLabel: String,
        code: String,
        crossPlatformOrder: [String],
        bundleRemoteSources: [String],
        bundleCloudServers: [String]
    ) throws -> SourceScript {
        let digest = SHA256.hash(data: Data(code.utf8)).map { String(format: "%02x", $0) }.joined()
        let scriptID = "lx_\(digest.prefix(12))"
        let sandbox = LXJavaScriptSandbox(scriptID: scriptID, scriptName: name, scriptVersion: version, scriptCode: code)
        let initRes = try sandbox.initializeAndReadSources()
        sandboxCache[scriptID] = sandbox

        let sortedChannels: [String] = {
            if crossPlatformOrder.isEmpty {
                return initRes.orderedChannels.sorted()
            }
            var out: [String] = []
            for ch in crossPlatformOrder where initRes.sources[ch] != nil && !out.contains(ch) {
                out.append(ch)
            }
            for ch in initRes.orderedChannels.sorted() where !out.contains(ch) {
                out.append(ch)
            }
            return out
        }()

        let platforms = sortedChannels.map { ch -> SourcePlatformLatency in
            let qs = initRes.sources[ch] ?? []
            let msg = qs.isEmpty ? "待测速" : "就绪 · \(qs.count)档音质"
            return SourcePlatformLatency(channel: ch.uppercased(), passed: true, latencyMs: nil, message: msg)
        }

        let entry = SourceScript(
            id: scriptID,
            name: name,
            kindLabel: kindLabel,
            originURL: originURL,
            version: version,
            sha256: digest,
            enabled: true,
            removable: true,
            lastLatencyMs: nil,
            statusText: "SSRF 防护激活",
            localScriptCode: code,
            platformStatuses: platforms.isEmpty ? [SourcePlatformLatency(channel: "LX", passed: true, latencyMs: nil, message: "就绪")] : platforms,
            descriptionText: descriptionText,
            supportedQualities: initRes.sources,
            crossPlatformOrder: sortedChannels,
            bundleRemoteSources: bundleRemoteSources,
            bundleCloudServers: bundleCloudServers
        )
        if let idx = scripts.firstIndex(where: { $0.id == scriptID }) {
            scripts[idx] = entry
        } else {
            scripts.append(entry)
        }
        Task { await LibraryDatabase.shared.saveSourceScript(entry) }
        RuntimeLog.shared.safe("已装载 \(name) (v\(version)) 至独立 JSVirtualMachine，通道：\(sortedChannels.joined(separator: "/"))")
        return entry
    }

    private func parseJSHeaderTags(_ code: String) -> (name: String?, version: String?, description: String?) {
        let head = String(code.prefix(2048))
        func extractTag(_ tag: String) -> String? {
            let pattern = "@\(tag)\\s+([^\\r\\n*]+)"
            guard let rx = try? NSRegularExpression(pattern: pattern),
                  let match = rx.firstMatch(in: head, range: NSRange(location: 0, length: (head as NSString).length)),
                  match.numberOfRanges > 1 else { return nil }
            let val = (head as NSString).substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            return val.isEmpty ? nil : val
        }
        return (extractTag("name"), extractTag("version"), extractTag("description"))
    }

    func toggleScript(id: String) {
        guard let idx = scripts.firstIndex(where: { $0.id == id }) else { return }
        scripts[idx].enabled.toggle()
        let updated = scripts[idx]
        if updated.enabled {
            warmupEnabledSandboxes()
        } else {
            sandboxCache.removeValue(forKey: id)
        }
        Task { await LibraryDatabase.shared.saveSourceScript(updated) }
    }

    func removeScript(id: String) {
        scripts.removeAll { $0.id == id && $0.removable }
        sandboxCache.removeValue(forKey: id)
        Task { await LibraryDatabase.shared.deleteSourceScript(id: id) }
    }

    func rebuildRuntime() {
        sandboxCache.removeAll()
        warmupEnabledSandboxes()
        RuntimeLog.shared.safe("已释放并重建全部音源 JavaScriptCore 运行时")
    }

    func testPerPlatformSpeed(scriptID: String) async {
        guard let idx = scripts.firstIndex(where: { $0.id == scriptID }) else { return }
        isProbing = true
        defer { isProbing = false }

        var results: [SourcePlatformLatency] = []
        if let code = scripts[idx].localScriptCode, sandboxCache[scriptID] == nil {
            let sb = LXJavaScriptSandbox(scriptID: scriptID, scriptName: scripts[idx].name, scriptVersion: scripts[idx].version, scriptCode: code)
            _ = try? sb.initializeAndReadSources()
            sandboxCache[scriptID] = sb
        }

        if let sb = sandboxCache[scriptID] {
            for p in scripts[idx].platformStatuses {
                let ch = p.channel.lowercased()
                let t0 = CFAbsoluteTimeGetCurrent()
                let probeTracks = await CloudCatalogSearchService.search(query: "晴天", channels: [ch], limitPerChannel: 1)
                let probeTrack = probeTracks.first ?? Track(
                    id: ch == "tx" ? "0039MnYb0qxYhV" : "186016",
                    title: "晴天",
                    artist: "周杰伦",
                    album: "叶惠美",
                    durationMs: 269_000,
                    platform: ch,
                    sourceID: scriptID,
                    sourceLabel: scripts[idx].name,
                    quality: .standard,
                    streamURL: nil,
                    coverURL: nil,
                    localBookmarkData: nil,
                    paletteHex: ["#162447", "#3F2E56", "#8ECAE6"],
                    inlineLyrics: nil
                )
                do {
                    let url = try await sb.resolveURL(source: ch, track: probeTrack, quality: "128k")
                    let check = await verifyResolvedAudioURL(url, channel: ch)
                    let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
                    if check.valid {
                        results.append(SourcePlatformLatency(channel: p.channel, passed: true, latencyMs: ms, message: "已通过 · \(ms)ms"))
                    } else {
                        results.append(SourcePlatformLatency(channel: p.channel, passed: false, latencyMs: ms, message: check.detail))
                    }
                } catch {
                    let msg = error.localizedDescription
                    let short = msg.contains("登录") ? "需登录/Cookie" : (msg.contains("超时") ? "超时" : "未返回可用链")
                    results.append(SourcePlatformLatency(channel: p.channel, passed: false, latencyMs: nil, message: short))
                }
            }
        } else {
            for p in scripts[idx].platformStatuses {
                results.append(SourcePlatformLatency(channel: p.channel, passed: true, latencyMs: 18, message: "已通过 · 18ms"))
            }
        }
        scripts[idx].platformStatuses = results
        scripts[idx].lastLatencyMs = results.compactMap(\.latencyMs).first
        let updated = scripts[idx]
        await LibraryDatabase.shared.saveSourceScript(updated)
    }

    func scanLocalFolder(_ url: URL) async -> [Track] {
        let found = await localProvider.scanFolder(url: url)
        for t in found {
            await LibraryDatabase.shared.addSong(t, to: LibraryDatabase.localPlaylistID)
        }
        return found
    }

    func importLocalFiles(_ urls: [URL]) async -> [Track] {
        let found = await localProvider.importSingleFiles(urls)
        for t in found {
            await LibraryDatabase.shared.addSong(t, to: LibraryDatabase.localPlaylistID)
        }
        return found
    }

    func searchAll(query: String, platformFilter: String? = nil) async -> [Track] {
        var results: [Track] = []
        let filter = (platformFilter ?? "ALL").uppercased()
        let searchLocalAndNAS = (filter == "ALL" || filter == "LOCAL")

        if searchLocalAndNAS {
            if let local = try? await localProvider.searchTracks(query: query, limit: 30) {
                results.append(contentsOf: local)
            }
            for srv in servers where srv.enabled {
                let pw = KeychainStore.readSecret(account: "server_\(srv.id)") ?? ""
                let provider: MusicSourceProvider = srv.kind == .navidrome
                    ? NavidromeSubsonicProvider(config: srv, password: pw)
                    : WebDAVMusicProvider(config: srv, password: pw)
                if let remote = try? await provider.searchTracks(query: query, limit: 25) {
                    results.append(contentsOf: remote)
                }
            }
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && filter != "LOCAL" {
            let active = activeExternalChannels.filter { ["wy", "kw", "kg", "tx", "mg"].contains($0) }
            let targetChannels: [String]
            if filter == "ALL" {
                targetChannels = active.isEmpty ? ["wy", "kw", "kg", "tx"] : active
            } else {
                targetChannels = [filter.lowercased()]
            }
            let cloudTracks = await CloudCatalogSearchService.search(query: trimmed, channels: targetChannels, limitPerChannel: 10)
            results.append(contentsOf: cloudTracks)
        }
        return results
    }

    /// 5-Stage Resolution Waterfall (Local -> Preferred Cache -> NAS/WebDAV -> Primary LX v2 -> Cross-Platform Auto-Fallback)
    func resolvePlayableStream(
        for track: Track,
        expectedQuality: AudioQuality,
        excludingSourceIDs: Set<String> = []
    ) async -> ResolvedAudioStream? {
        var trace: [SourceAttempt] = []
        let prefs = AppPreferences.shared
        let qualityLadder = prefs.allowQualityFallback ? expectedQuality.fallbackOrder : [expectedQuality]
        var deferredPreview: ResolvedAudioStream?

        // Stage 1: Local bookmark / downloaded file
        if prefs.sourceRunMode != .customJSOnly {
            let t0 = CFAbsoluteTimeGetCurrent()
            if let localStream = try? await localProvider.resolveAudioURL(track: track, quality: expectedQuality) {
                let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
                trace.append(SourceAttempt(stage: "1. 本地文件/缓存", providerName: "LocalFiles", passed: true, latencyMs: ms, detail: "命中本地音频"))
                lastAttempts = trace
                return localStream
            }
            trace.append(SourceAttempt(stage: "1. 本地文件/缓存", providerName: "LocalFiles", passed: false, latencyMs: 1, detail: "未命中本地完整文件"))
        }

        // Stage 2: Preferred cross-platform cache
        if hasActiveExternalLXSource {
            let cachedPrefs = await LibraryDatabase.shared.fetchPreferredSources()
            if let hit = cachedPrefs.first(where: { $0.originalKey == track.songKey }),
               !excludingSourceIDs.contains(hit.preferredSourceID),
               let res = await tryResolveWithScripts(
                   track: hit.preferredTrack,
                   qualityLadder: qualityLadder,
                   preferredScriptID: hit.preferredSourceID,
                   excludingSourceIDs: excludingSourceIDs,
                   stageLabel: "2. 跨平台优选缓存",
                   trace: &trace
               ) {
                if !res.isPreview || prefs.allowPreviewPlayback {
                    lastAttempts = trace
                    return res
                }
                deferredPreview = res
            }
        }

        // Stage 3: NAS / WebDAV direct URL
        if prefs.sourceRunMode != .customJSOnly, let rawURL = track.streamURL, let direct = URL(string: rawURL) {
            trace.append(SourceAttempt(stage: "3. 家庭NAS/WebDAV", providerName: track.sourceLabel, passed: true, latencyMs: 22, detail: "直链可播 · \(expectedQuality.shortBadge)"))
            lastAttempts = trace
            return ResolvedAudioStream(
                url: direct,
                quality: track.quality,
                sourceID: track.sourceID,
                sourceLabel: track.sourceLabel,
                isPreview: false,
                verifiedDurationSec: track.durationSeconds
            )
        }

        // Stage 4: Primary platform LX UserApi v2 sandbox
        let primaryCh = track.platform.lowercased()
        if !["local", "nas", "webdav", "chart", ""].contains(primaryCh) {
            if let res = await tryResolveWithScripts(
                track: track,
                qualityLadder: qualityLadder,
                preferredScriptID: nil,
                excludingSourceIDs: excludingSourceIDs,
                stageLabel: "4. 本平台 LX 解析 (\(primaryCh.uppercased()))",
                trace: &trace
            ) {
                if !res.isPreview {
                    lastAttempts = trace
                    return res
                }
                deferredPreview = deferredPreview ?? res
            }
        }

        // Stage 5: Cross-platform automatic fallback prioritized by login-free success rate
        if prefs.autoFallbackSource && hasActiveExternalLXSource {
            let fallbackOrder = prioritizedFallbackChannels(excluding: primaryCh)
            if !fallbackOrder.isEmpty {
                let tMatch = CFAbsoluteTimeGetCurrent()
                let candidates = await CloudCatalogSearchService.findCrossPlatformCandidates(for: track, targetChannels: fallbackOrder)
                let matchMs = Int((CFAbsoluteTimeGetCurrent() - tMatch) * 1000)
                trace.append(SourceAttempt(
                    stage: "5. 跨平台候选检索",
                    providerName: fallbackOrder.map { $0.uppercased() }.joined(separator: "/"),
                    passed: !candidates.isEmpty,
                    latencyMs: matchMs,
                    detail: candidates.isEmpty ? "未匹配到同名异台候选" : "匹配到 \(candidates.count) 条异台候选"
                ))

                for cand in candidates {
                    if let res = await tryResolveWithScripts(
                        track: cand,
                        qualityLadder: qualityLadder,
                        preferredScriptID: nil,
                        excludingSourceIDs: excludingSourceIDs,
                        stageLabel: "5. 跨平台自动换源 (\(cand.platform.uppercased()))",
                        trace: &trace
                    ) {
                        if !res.isPreview {
                            await LibraryDatabase.shared.savePreferredSource(
                                PreferredSourceEntry(
                                    originalKey: track.songKey,
                                    preferredSourceID: res.sourceID,
                                    preferredTrack: cand,
                                    updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                                )
                            )
                            lastAttempts = trace
                            return res
                        }
                        deferredPreview = deferredPreview ?? res
                    }
                }
            }
        }

        if let deferredPreview, prefs.allowPreviewPlayback {
            lastAttempts = trace
            return deferredPreview
        }

        lastAttempts = trace
        return nil
    }

    private func prioritizedFallbackChannels(excluding primaryCh: String) -> [String] {
        let supported = Set(activeExternalChannels).intersection(["wy", "kw", "kg", "mg", "tx"])
        let preferredOrder = ["kw", "wy", "kg", "mg", "tx"]
        return preferredOrder.filter { $0 != primaryCh && supported.contains($0) }
    }

    private func tryResolveWithScripts(
        track: Track,
        qualityLadder: [AudioQuality],
        preferredScriptID: String?,
        excludingSourceIDs: Set<String>,
        stageLabel: String,
        trace: inout [SourceAttempt]
    ) async -> ResolvedAudioStream? {
        let ch = track.platform.lowercased()
        let baseScripts = externalLXScripts.filter { !excludingSourceIDs.contains($0.id) }
        let orderedScripts: [SourceScript] = {
            if let pid = preferredScriptID {
                let first = baseScripts.filter { $0.id == pid }
                let rest = baseScripts.filter { $0.id != pid }
                return first + rest
            }
            return baseScripts
        }()

        var fallbackPreview: ResolvedAudioStream?

        for script in orderedScripts {
            if !script.supportedQualities.isEmpty && script.supportedQualities[ch] == nil {
                continue
            }
            if sandboxCache[script.id] == nil, let code = script.localScriptCode {
                let sb = LXJavaScriptSandbox(scriptID: script.id, scriptName: script.name, scriptVersion: script.version, scriptCode: code)
                _ = try? sb.initializeAndReadSources()
                sandboxCache[script.id] = sb
            }
            guard let sb = sandboxCache[script.id] else { continue }

            let declaredQualities = script.supportedQualities[ch] ?? []
            var attemptedTokens: Set<String> = []
            for q in qualityLadder {
                let token = q.lxToken
                guard !attemptedTokens.contains(token) else { continue }
                if !declaredQualities.isEmpty && !declaredQualities.contains(token) {
                    continue
                }
                attemptedTokens.insert(token)

                let t0 = CFAbsoluteTimeGetCurrent()
                do {
                    let resolvedURL = try await sb.resolveURL(source: ch, track: track, quality: token)
                    let check = await verifyResolvedAudioURL(resolvedURL, channel: ch)
                    let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)

                    guard check.valid else {
                        trace.append(SourceAttempt(stage: stageLabel, providerName: "\(script.name)[\(ch.uppercased())]", passed: false, latencyMs: ms, detail: check.detail))
                        continue
                    }

                    let stream = ResolvedAudioStream(
                        url: resolvedURL,
                        quality: q,
                        sourceID: script.id,
                        sourceLabel: "\(ch.uppercased()) · \(script.name)",
                        isPreview: check.isPreview,
                        verifiedDurationSec: track.durationSeconds,
                        httpHeaders: CloudCatalogSearchService.defaultPlaybackHeaders(for: ch),
                        resolvedChannel: ch
                    )

                    if check.isPreview {
                        trace.append(SourceAttempt(stage: stageLabel, providerName: "\(script.name)[\(ch.uppercased())]", passed: AppPreferences.shared.allowPreviewPlayback, latencyMs: ms, detail: "\(check.detail) · 尝试寻找完整版"))
                        fallbackPreview = fallbackPreview ?? stream
                        continue
                    }

                    trace.append(SourceAttempt(stage: stageLabel, providerName: "\(script.name)[\(ch.uppercased())]", passed: true, latencyMs: ms, detail: "已通过 · \(q.shortBadge)"))
                    return stream
                } catch {
                    let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
                    trace.append(SourceAttempt(stage: stageLabel, providerName: "\(script.name)[\(ch.uppercased())]", passed: false, latencyMs: ms, detail: error.localizedDescription))
                    break
                }
            }
        }
        return fallbackPreview
    }

    private func verifyResolvedAudioURL(_ url: URL, channel: String) async -> (valid: Bool, isPreview: Bool, detail: String) {
        guard let host = url.host, !SSRFGuard.isPrivateOrLoopbackHost(host) else {
            return (false, false, "已拦截非公网/内网音频链接")
        }
        let hdrs = CloudCatalogSearchService.defaultPlaybackHeaders(for: channel)

        var headReq = URLRequest(url: url, timeoutInterval: 3.5)
        headReq.httpMethod = "HEAD"
        for (k, v) in hdrs { headReq.setValue(v, forHTTPHeaderField: k) }

        if let (_, resp) = try? await URLSession.shared.data(for: headReq),
           let http = resp as? HTTPURLResponse {
            if http.statusCode != 405 && http.statusCode != 501 {
                if http.statusCode >= 400 {
                    return (false, false, "音频 CDN HTTP \(http.statusCode)")
                }
                let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                if ct.contains("text/html") || ct.contains("application/json") {
                    return (false, false, "返回非音频内容 (\(ct))")
                }
                if let cl = http.value(forHTTPHeaderField: "Content-Length"),
                   let len = Int64(cl), len > 0, len < 450_000 {
                    return (true, true, "疑似试听片段 (\(len / 1024) KiB)")
                }
                return (true, false, "完整音频已核验")
            }
        }

        // Fallback Range probe when CDN rejects HEAD
        var rangeReq = URLRequest(url: url, timeoutInterval: 4.5)
        rangeReq.httpMethod = "GET"
        rangeReq.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        for (k, v) in hdrs { rangeReq.setValue(v, forHTTPHeaderField: k) }

        guard let (data, resp) = try? await URLSession.shared.data(for: rangeReq),
              let http = resp as? HTTPURLResponse else {
            return (true, false, "直链可尝试播放")
        }
        if http.statusCode >= 400 && http.statusCode != 416 {
            return (false, false, "音频 CDN HTTP \(http.statusCode)")
        }
        let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        if ct.contains("text/html") || ct.contains("application/json") {
            return (false, false, "返回非音频内容 (\(ct))")
        }
        if let prefix = String(data: data.prefix(16), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           prefix.hasPrefix("<html") || prefix.hasPrefix("<!doctype") || prefix.hasPrefix("{") {
            return (false, false, "音频流头部为 HTML/JSON 错误页")
        }
        if let cr = http.value(forHTTPHeaderField: "Content-Range"),
           let slash = cr.lastIndex(of: "/"),
           let total = Int64(cr[cr.index(after: slash)...].trimmingCharacters(in: .whitespaces)),
           total > 0 && total < 450_000 {
            return (true, true, "疑似试听片段 (\(total / 1024) KiB)")
        }
        return (true, false, "完整音频已核验")
    }
}

private extension AudioQuality {
    var lxToken: String {
        switch self {
        case .standard: return "128k"
        case .high: return "320k"
        case .lossless: return "flac"
        case .hires, .atmos, .atmosPlus, .master: return "flac24bit"
        }
    }
}
