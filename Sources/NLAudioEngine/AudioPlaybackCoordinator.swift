import Accelerate
@preconcurrency import ActivityKit
import AVFoundation
import Foundation
import MediaPlayer
import Network
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class AudioPlaybackCoordinator {
    static let shared = AudioPlaybackCoordinator()

    var queue: [Track] = []
    var currentIndex: Int = 0
    var isPlaying: Bool = false
    var currentTime: Double = 0
    var duration: Double = 0
    var playbackRate: Float = 1.0
    var loopMode: LoopMode = .list
    var activeQuality: AudioQuality = .lossless
    var currentLyrics: LyricDocument = LyricDocument(lines: [], source: .none)
    var isCurrentFavorite: Bool = false
    var currentEnergy: Double = 0.0
    var spectrumBands: [Double] = Array(repeating: 0.12, count: 24)
    var sleepRemainingSeconds: Int? = nil
    var isResolvingSource: Bool = false
    var isBuffering: Bool = false
    var activeSourceNotice: String? = nil
    var playbackStatusToast: String? = nil
    var needsSourceImportPrompt: Bool = false
    var dynamicCoverColor: Color? = nil
    var isOnCellularNetwork: Bool = false

    private var visualizerObserversCount: Int = 0
    private var isVisualizerVisible: Bool { visualizerObserversCount > 0 }

    // DSP Parameters
    var eqPresetName: String = "流行"
    var eqGains: [Float] = EQPresets.presets[1].gains
    var reverbWetDry: Float = 22
    var spatialStrength: Float = 40

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 10)
    private let reverbNode = AVAudioUnitReverb()
    private let envNode = AVAudioEnvironmentNode()
    private let pathMonitor = NWPathMonitor()

    private var remotePlayer: AVPlayer?
    private var currentAudioFile: AVAudioFile?
    private var seekOffsetSeconds: Double = 0
    private var tickerTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var accumulatedListenMs: Int64 = 0
    private var lastLyricIndex: Int = -1
    private var activeSessionID = UUID()
    private var itemEndObserver: NSObjectProtocol?
    private var itemFailObserver: NSObjectProtocol?
    private var continuousBufferTicks = 0
    private var preloadedKeyAttempted: String?
    private var preloadedStreams: [String: ResolvedAudioStream] = [:]

    var hasActiveTrack: Bool {
        queue.indices.contains(currentIndex)
    }

    var currentTrack: Track {
        guard queue.indices.contains(currentIndex) else { return .idlePlaceholder }
        return queue[currentIndex]
    }

    func beginVisualizerObservation() {
        visualizerObserversCount += 1
    }

    func endVisualizerObservation() {
        visualizerObserversCount = max(0, visualizerObserversCount - 1)
    }

    var activeLyricIndex: Int {
        let targetMs = Int(currentTime * 1000) + AppPreferences.shared.lyricOffsetMs
        var idx = 0
        for (i, line) in currentLyrics.lines.enumerated() where targetMs >= line.startMs {
            idx = i
        }
        return idx
    }

    var isRemoteStreaming: Bool {
        remotePlayer != nil
    }

    var expectedNetworkQuality: AudioQuality {
        isOnCellularNetwork ? AppPreferences.shared.cellularQuality : AppPreferences.shared.wifiQuality
    }

    private var playbackStateFileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("last_playback_state.json")
    }

    private init() {
        setupAudioGraph()
        setupSessionAndNotifications()
        setupRemoteCommands()
        setupNetworkMonitor()
        Task {
            await loadInitialQueue()
        }
    }

    private func setupNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let cellular = path.usesInterfaceType(.cellular)
            Task { @MainActor in
                self?.isOnCellularNetwork = cellular
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.personal.nlmusic.netmon"))
    }

    private func loadInitialQueue() async {
        let isRealTrack: (Track) -> Bool = { track in
            !track.id.hasPrefix("demo_") && track.sourceID != "builtin_demo"
        }

        if AppPreferences.shared.rememberPlaybackProgress,
           let data = try? Data(contentsOf: playbackStateFileURL),
           let saved = try? JSONDecoder().decode(PersistedPlaybackState.self, from: data) {
            let filtered = saved.queue.filter(isRealTrack)
            if !filtered.isEmpty {
                queue = filtered
                currentIndex = max(0, min(filtered.count - 1, saved.currentIndex))
                currentTime = max(0, saved.currentTime)
                duration = currentTrack.durationSeconds
            }
        }

        if queue.isEmpty {
            let auds = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.auditionPlaylistID).filter(isRealTrack)
            if !auds.isEmpty {
                queue = auds
                currentIndex = 0
                duration = currentTrack.durationSeconds
            }
        }

        guard hasActiveTrack else { return }
        await refreshFavoriteFlag()
        await loadLyricsForCurrent()
        await refreshDynamicCoverColor()
    }

    private func savePlaybackState() {
        guard AppPreferences.shared.rememberPlaybackProgress, !queue.isEmpty else { return }
        let state = PersistedPlaybackState(queue: Array(queue.prefix(80)), currentIndex: min(currentIndex, 79), currentTime: currentTime)
        let targetURL = playbackStateFileURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(state) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }

    private func setupAudioGraph() {
        engine.attach(playerNode)
        engine.attach(timePitch)
        engine.attach(eqNode)
        engine.attach(reverbNode)
        engine.attach(envNode)

        for (i, freq) in EQPresets.centerFrequencies.enumerated() {
            let band = eqNode.bands[i]
            band.filterType = .parametric
            band.frequency = freq
            band.bandwidth = 1.0
            band.gain = eqGains[i]
            band.bypass = false
        }
        reverbNode.loadFactoryPreset(.mediumHall)
        reverbNode.wetDryMix = reverbWetDry * 0.6

        engine.connect(playerNode, to: timePitch, format: nil)
        engine.connect(timePitch, to: eqNode, format: nil)
        engine.connect(eqNode, to: reverbNode, format: nil)
        engine.connect(reverbNode, to: envNode, format: nil)
        engine.connect(envNode, to: engine.mainMixerNode, format: nil)

        let mixerFormat = engine.mainMixerNode.outputFormat(forBus: 0)
        engine.mainMixerNode.installTap(onBus: 0, bufferSize: 1024, format: mixerFormat) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let count = vDSP_Length(buffer.frameLength)
            var rms: Float = 0
            vDSP_rmsqv(channel, 1, &rms, count)
            let energy = min(1.0, Double(rms) * 4.5)

            var bands: [Double] = []
            let step = max(1, Int(count) / 24)
            for b in 0..<24 {
                let sample = abs(Double(channel[min(Int(count) - 1, b * step)]))
                bands.append(min(1.0, sample * 3.8 + 0.08))
            }
            let capturedBands = bands
            Task { @MainActor in
                guard let self, self.isVisualizerVisible else { return }
                self.currentEnergy = energy
                self.spectrumBands = capturedBands
            }
        }
    }

    private func setupSessionAndNotifications() {
        configureAudioSession()
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            guard let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
                  reason == .oldDeviceUnavailable else { return }
            Task { @MainActor in
                if AppPreferences.shared.pauseOnBluetoothDisconnect && self?.isPlaying == true {
                    self?.pause()
                    RuntimeLog.shared.audio("检测到蓝牙/耳机断开，已自动暂停播放")
                }
            }
        }
    }

    func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = AppPreferences.shared.simultaneousPlayback ? [.mixWithOthers] : []
        try? session.setCategory(.playback, mode: .default, options: options)
        try? session.setActive(true)
    }

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
    }

    // MARK: - Playback Actions
    func showToast(_ message: String) {
        playbackStatusToast = message
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled {
                playbackStatusToast = nil
            }
        }
    }

    func playTrack(_ track: Track, in list: [Track]? = nil) {
        if let list, !list.isEmpty {
            queue = list
        }
        if let idx = queue.firstIndex(where: { $0.songKey == track.songKey }) {
            currentIndex = idx
        } else {
            queue.insert(track, at: 0)
            currentIndex = 0
        }
        startCurrentTrack()
    }

    func switchQuality(_ quality: AudioQuality) {
        if isOnCellularNetwork {
            AppPreferences.shared.cellularQuality = quality
        } else {
            AppPreferences.shared.wifiQuality = quality
        }
        activeQuality = quality
        guard hasActiveTrack else { return }
        preloadedStreams.removeValue(forKey: currentTrack.songKey)
        showToast("正在切换音质：\(quality.shortBadge)...")
        startCurrentTrack(seekTo: currentTime)
    }

    func refreshLyrics() async {
        guard hasActiveTrack else { return }
        await loadLyricsForCurrent()
        showToast("已刷新当前曲目歌词")
    }

    func startCurrentTrack(seekTo initialSeek: Double = 0) {
        stopPlaybackEngines()
        guard hasActiveTrack else {
            isPlaying = false
            isResolvingSource = false
            isBuffering = false
            showToast("暂无待播曲目，请先从首页或搜索选歌")
            return
        }
        let track = currentTrack
        let sessionID = UUID()
        activeSessionID = sessionID
        currentTime = initialSeek
        seekOffsetSeconds = initialSeek
        duration = track.durationSeconds
        activeQuality = expectedNetworkQuality
        isPlaying = true
        isBuffering = false
        continuousBufferTicks = 0
        preloadedKeyAttempted = nil
        needsSourceImportPrompt = false
        isResolvingSource = true
        activeSourceNotice = "正在解析音源..."
        lastLyricIndex = -1
        savePlaybackState()

        Task {
            await refreshFavoriteFlag()
            await refreshDynamicCoverColor()
            await loadLyricsForCurrent()
            await LibraryDatabase.shared.addSong(track, to: LibraryDatabase.auditionPlaylistID)
            await LibraryDatabase.shared.recordListening(track: track, deltaMillis: 0, playIncrement: 1)

            let isCloudTrack = track.streamURL == nil && track.localBookmarkData == nil
            if isCloudTrack && !SourceOrchestrator.shared.hasActiveExternalLXSource {
                if let offlineHit = await LibraryDatabase.shared.fetchDownloadedTrackPath(songKey: track.songKey) {
                    RuntimeLog.shared.info("命中离线下载文件: \(offlineHit)")
                } else {
                    guard activeSessionID == sessionID else { return }
                    isResolvingSource = false
                    isPlaying = false
                    needsSourceImportPrompt = true
                    activeSourceNotice = "未导入音源包 · 点此导入"
                    showToast("请先导入 lx-userapi-v2 .json / .js 音源包即可免登录播放")
                    updateNowPlayingInfo()
                    return
                }
            }

            let resolved: ResolvedAudioStream?
            if let cached = preloadedStreams.removeValue(forKey: track.songKey), cached.quality == expectedNetworkQuality {
                resolved = cached
            } else {
                resolved = await SourceOrchestrator.shared.resolvePlayableStream(for: track, expectedQuality: expectedNetworkQuality)
            }
            guard activeSessionID == sessionID else { return }
            isResolvingSource = false

            if let resolved {
                activeQuality = resolved.quality
                activeSourceNotice = "\(resolved.sourceLabel) · \(resolved.quality.shortBadge)"
                if resolved.url.isFileURL {
                    startLocalFileEngine(url: resolved.url, initialSeek: initialSeek)
                } else {
                    startRemoteAVPlayer(url: resolved.url, headers: resolved.httpHeaders, initialSeek: initialSeek)
                }
            } else {
                isPlaying = false
                activeSourceNotice = "暂无可用免登录直链"
                showToast("暂无可用免登录直链 · 请在「音源设置」装载伴随在线音源")
                RuntimeLog.shared.error("音源解析失败: \(track.title) (\(track.platform))")
            }
            updateNowPlayingInfo()
            syncLiveActivity()
        }
        startTicker()
    }

    private func refreshDynamicCoverColor() async {
        guard let raw = currentTrack.coverURL, let url = URL(string: raw), !raw.isEmpty else {
            dynamicCoverColor = Color(hex: currentTrack.paletteHex.last ?? "#E06D7D")
            return
        }
        if let (data, _) = try? await URLSession.shared.data(from: url),
           let uiImg = UIImage(data: data),
           let avg = Color.dominantColor(from: uiImg) {
            dynamicCoverColor = avg
        }
    }

    private func preloadNextIfNeeded() {
        guard AppPreferences.shared.preloadNextTrack,
              queue.count > 1,
              duration > 30,
              (duration - currentTime) <= 25 else { return }
        let nextIdx = (currentIndex + 1) % queue.count
        let nextTrack = queue[nextIdx]
        guard preloadedKeyAttempted != nextTrack.songKey,
              preloadedStreams[nextTrack.songKey] == nil else { return }
        preloadedKeyAttempted = nextTrack.songKey
        let targetQ = expectedNetworkQuality
        Task {
            if let stream = await SourceOrchestrator.shared.resolvePlayableStream(for: nextTrack, expectedQuality: targetQ) {
                preloadedStreams[nextTrack.songKey] = stream
                RuntimeLog.shared.info("已预加载下一首直链: \(nextTrack.title)")
            }
        }
    }

    private func startLocalFileEngine(url: URL, initialSeek: Double = 0) {
        do {
            let file = try AVAudioFile(forReading: url)
            currentAudioFile = file
            duration = Double(file.length) / file.fileFormat.sampleRate
            if !engine.isRunning {
                try engine.start()
            }
            if initialSeek > 1 {
                let startFrame = AVAudioFramePosition(initialSeek * file.fileFormat.sampleRate)
                let rem = max(0, file.length - startFrame)
                if rem > 0 {
                    playerNode.scheduleSegment(file, startingFrame: startFrame, frameCount: AVAudioFrameCount(rem), at: nil)
                }
            } else {
                playerNode.scheduleFile(file, at: nil)
            }
            playerNode.play()
        } catch {
            RuntimeLog.shared.error("本地音频引擎播放失败: \(error.localizedDescription)")
            isPlaying = false
            showToast("本地音频播放失败：\(error.localizedDescription)")
        }
    }

    private func startRemoteAVPlayer(url: URL, headers: [String: String] = [:], initialSeek: Double = 0) {
        let options: [String: Any]? = headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)

        itemEndObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.handleTrackDidFinish()
            }
        }
        itemFailObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] note in
            let errText = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "音频流加载中断"
            Task { @MainActor in
                guard let self else { return }
                RuntimeLog.shared.error("AVPlayer 播放失败: \(errText)")
                self.isPlaying = false
                self.isBuffering = false
                self.showToast("音频流加载失败：\(errText)")
            }
        }

        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = true
        player.defaultRate = playbackRate
        remotePlayer = player
        if initialSeek > 1 {
            player.seek(to: CMTime(seconds: initialSeek, preferredTimescale: 600))
        }
        if isPlaying {
            player.play()
        }
        Task {
            if let cmDuration = try? await asset.load(.duration) {
                let sec = cmDuration.seconds
                if sec.isFinite && sec > 5 {
                    await MainActor.run {
                        self.duration = sec
                        self.updateNowPlayingInfo()
                    }
                }
            }
        }
    }

    private func stopPlaybackEngines() {
        if let itemEndObserver {
            NotificationCenter.default.removeObserver(itemEndObserver)
            self.itemEndObserver = nil
        }
        if let itemFailObserver {
            NotificationCenter.default.removeObserver(itemFailObserver)
            self.itemFailObserver = nil
        }
        playerNode.stop()
        remotePlayer?.pause()
        remotePlayer = nil
        currentAudioFile = nil
    }

    private func handleTrackDidFinish() {
        if loopMode == .single {
            seek(to: 0)
            play()
        } else {
            next()
        }
    }

    func togglePlayPause() {
        guard hasActiveTrack else {
            showToast("请先从首页或搜索选择一首歌曲")
            return
        }
        isPlaying ? pause() : play()
    }

    func play() {
        guard hasActiveTrack else { return }
        if currentAudioFile == nil && remotePlayer == nil {
            startCurrentTrack(seekTo: currentTime)
            return
        }
        isPlaying = true
        if currentAudioFile != nil {
            if !engine.isRunning { try? engine.start() }
            playerNode.play()
        }
        remotePlayer?.play()
        remotePlayer?.rate = playbackRate
        startTicker()
        updateNowPlayingInfo()
        syncLiveActivity()
    }

    func pause() {
        isPlaying = false
        isBuffering = false
        continuousBufferTicks = 0
        playerNode.pause()
        remotePlayer?.pause()
        tickerTask?.cancel()
        savePlaybackState()
        updateNowPlayingInfo()
        syncLiveActivity()
    }

    func next() {
        guard !queue.isEmpty else { return }
        switch loopMode {
        case .shuffle:
            currentIndex = Int.random(in: 0..<queue.count)
        case .single, .list:
            currentIndex = (currentIndex + 1) % queue.count
        }
        startCurrentTrack()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        currentIndex = (currentIndex - 1 + queue.count) % queue.count
        startCurrentTrack()
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(duration, seconds))
        currentTime = clamped
        seekOffsetSeconds = clamped
        if let file = currentAudioFile {
            let sr = file.fileFormat.sampleRate
            let startFrame = AVAudioFramePosition(clamped * sr)
            let remaining = max(0, file.length - startFrame)
            playerNode.stop()
            if remaining > 0 {
                playerNode.scheduleSegment(file, startingFrame: startFrame, frameCount: AVAudioFrameCount(remaining), at: nil)
                if isPlaying { playerNode.play() }
            }
        }
        if let remotePlayer {
            remotePlayer.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        }
        updateNowPlayingInfo()
        syncLiveActivity()
    }

    func setSpeed(_ rate: Float) {
        playbackRate = rate
        timePitch.rate = rate
        remotePlayer?.defaultRate = rate
        if isPlaying {
            remotePlayer?.rate = rate
        }
        updateNowPlayingInfo()
    }

    func applyEQBand(_ index: Int, gainDB: Float) {
        guard eqGains.indices.contains(index), eqNode.bands.indices.contains(index) else { return }
        eqGains[index] = gainDB
        eqNode.bands[index].gain = gainDB
        eqPresetName = "自定义"
    }

    func applyEQPreset(name: String, gains: [Float]) {
        eqPresetName = name
        eqGains = gains
        for (i, g) in gains.enumerated() where eqNode.bands.indices.contains(i) {
            eqNode.bands[i].gain = g
        }
        RuntimeLog.shared.audio("已应用均衡器预设: \(name)")
    }

    func setReverb(_ value: Float) {
        reverbWetDry = value
        reverbNode.wetDryMix = value * 0.7
    }

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        guard let minutes, minutes > 0 else {
            sleepRemainingSeconds = nil
            return
        }
        sleepRemainingSeconds = minutes * 60
        sleepTask = Task {
            while let rem = sleepRemainingSeconds, rem > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                sleepRemainingSeconds = rem - 1
            }
            sleepRemainingSeconds = nil
            pause()
            RuntimeLog.shared.audio("睡眠定时结束，已自动暂停")
        }
    }

    func toggleFavoriteCurrent() {
        guard hasActiveTrack else { return }
        let track = currentTrack
        Task {
            if isCurrentFavorite {
                await LibraryDatabase.shared.removeSong(songKey: track.songKey, from: LibraryDatabase.favoritesPlaylistID)
                showToast("已从我的收藏移除")
            } else {
                await LibraryDatabase.shared.addSong(track, to: LibraryDatabase.favoritesPlaylistID)
                showToast("已添加到我的收藏")
            }
            await refreshFavoriteFlag()
        }
    }

    func refreshFavoriteFlag() async {
        guard hasActiveTrack else {
            isCurrentFavorite = false
            return
        }
        isCurrentFavorite = await LibraryDatabase.shared.isFavorite(songKey: currentTrack.songKey)
    }

    private func loadLyricsForCurrent() async {
        guard hasActiveTrack else {
            currentLyrics = LyricDocument(lines: [], source: .none)
            return
        }
        let track = currentTrack
        if let raw = track.inlineLyrics, !raw.isEmpty {
            currentLyrics = LyricsParser.parse(raw, source: .embedded)
            return
        }

        let mirrors = SourceOrchestrator.shared.activeBundleCloudServers
        if track.platform.lowercased() == "wy", !mirrors.isEmpty,
           let cloudDoc = await LyricsParser.fetchFromCloudMirrors(songID: track.extraMeta["songmid"] ?? track.id, mirrors: mirrors) {
            currentLyrics = cloudDoc
            return
        }

        if let wyID = await CloudCatalogSearchService.resolveWYSongID(for: track),
           let wyRaw = await CloudCatalogSearchService.fetchWYLyricsRaw(songID: wyID) {
            let doc = LyricsParser.parse(
                wyRaw.lrc,
                translationRaw: wyRaw.tlyric,
                romanizationRaw: wyRaw.romalrc,
                source: .platform
            )
            if !doc.lines.isEmpty {
                currentLyrics = doc
                return
            }
        }

        if let remote = await LyricsParser.fetchFromLRCLIB(title: track.title, artist: track.artist) {
            currentLyrics = remote
        } else {
            currentLyrics = LyricsParser.parse("[00:00.00]\(track.title) - \(track.artist)", source: .demo)
        }
    }

    private func startTicker() {
        tickerTask?.cancel()
        tickerTask = Task {
            while isPlaying && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                if Task.isCancelled || !isPlaying || !hasActiveTrack { break }

                if isResolvingSource {
                    continue
                }

                if let remotePlayer {
                    if let item = remotePlayer.currentItem, item.status == .failed {
                        let msg = item.error?.localizedDescription ?? "音频地址失效或无法解码"
                        RuntimeLog.shared.error("远程音频流失败: \(msg)")
                        isBuffering = false
                        pause()
                        showToast("播放失败：\(msg)")
                        break
                    }
                    let waiting = (remotePlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate)
                    if isBuffering != waiting {
                        isBuffering = waiting
                    }
                    if waiting {
                        continuousBufferTicks += 1
                        if AppPreferences.shared.autoRecoverStall25s && continuousBufferTicks >= 125 {
                            continuousBufferTicks = 0
                            RuntimeLog.shared.audio("缓冲超过 25s，触发自动重解析续播")
                            showToast("缓冲超过 25 秒，正在重新解析音源...")
                            startCurrentTrack(seekTo: currentTime)
                            break
                        }
                    } else {
                        continuousBufferTicks = 0
                    }
                    let t = remotePlayer.currentTime().seconds
                    if t.isFinite && t >= 0 && abs(t - currentTime) >= 0.05 {
                        currentTime = t
                    }
                }

                if currentAudioFile == nil && remotePlayer != nil && isVisualizerVisible {
                    let phase = Date().timeIntervalSinceReferenceDate
                    currentEnergy = 0.45 + 0.35 * sin(phase * 4.2)
                    spectrumBands = (0..<24).map { i in
                        let bandIdx = min(9, i / 2)
                        let gainTerm = Double(eqGains[bandIdx]) * 0.04
                        let waveTerm = 0.32 * sin(phase * 5.0 + Double(i) * 0.45)
                        let val = 0.35 + gainTerm + waveTerm
                        return max(0.08, min(1.0, val))
                    }
                }

                accumulatedListenMs += 200
                if accumulatedListenMs >= 5000 {
                    let delta = accumulatedListenMs
                    accumulatedListenMs = 0
                    let t = currentTrack
                    savePlaybackState()
                    Task { await LibraryDatabase.shared.recordListening(track: t, deltaMillis: delta, playIncrement: 0) }
                }

                preloadNextIfNeeded()

                let activeIdx = activeLyricIndex
                if activeIdx != lastLyricIndex {
                    lastLyricIndex = activeIdx
                    if AppPreferences.shared.bluetoothFullLyrics {
                        updateNowPlayingInfo()
                    }
                    syncLiveActivity()
                    PiPLyricsController.shared.renderLyricFrame(
                        main: currentLyrics.lines.indices.contains(activeIdx) ? currentLyrics.lines[activeIdx].plainText : currentTrack.title,
                        sub: currentLyrics.lines.indices.contains(activeIdx) ? (currentLyrics.lines[activeIdx].translation ?? currentTrack.artist) : currentTrack.artist
                    )
                }

                if currentAudioFile == nil && remotePlayer == nil && currentTime >= duration {
                    handleTrackDidFinish()
                }
            }
        }
    }

    private func updateNowPlayingInfo() {
        guard hasActiveTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        let idx = activeLyricIndex
        let lyricTitle: String? = (AppPreferences.shared.bluetoothFullLyrics && isPlaying && currentLyrics.lines.indices.contains(idx))
            ? currentLyrics.lines[idx].plainText
            : nil
        let info: [String: Any] = [
            MPMediaItemPropertyTitle: lyricTitle ?? currentTrack.title,
            MPMediaItemPropertyArtist: lyricTitle != nil ? "\(currentTrack.title) - \(currentTrack.artist)" : currentTrack.artist,
            MPMediaItemPropertyAlbumTitle: currentTrack.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func syncLiveActivity() {
        guard hasActiveTrack,
              AppPreferences.shared.dynamicIslandLyricsEnabled,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }

        let idx = activeLyricIndex
        let curLine = currentLyrics.lines.indices.contains(idx) ? currentLyrics.lines[idx].plainText : currentTrack.title
        let nextLine = currentLyrics.lines.indices.contains(idx + 1) ? currentLyrics.lines[idx + 1].plainText : currentTrack.artist
        let now = Date()
        let state = NLMusicActivityAttributes.ContentState(
            title: currentTrack.title,
            artist: currentTrack.artist,
            sourceLabel: currentTrack.sourceLabel,
            currentLyric: curLine,
            nextLyric: nextLine,
            isPlaying: isPlaying,
            startTime: now.addingTimeInterval(-currentTime),
            endTime: now.addingTimeInterval(max(0, duration - currentTime))
        )

        let trackID = currentTrack.id
        Task {
            await Self.syncActivityAsync(trackID: trackID, state: state)
        }
    }

    nonisolated private static func syncActivityAsync(trackID: String, state: NLMusicActivityAttributes.ContentState) async {
        let content = ActivityContent(state: state, staleDate: nil)
        if let existing = Activity<NLMusicActivityAttributes>.activities.first {
            await existing.update(content)
        } else {
            let attrs = NLMusicActivityAttributes(trackID: trackID)
            _ = try? Activity.request(attributes: attrs, content: content)
        }
    }
}
