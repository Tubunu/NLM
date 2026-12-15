import Accelerate
@preconcurrency import ActivityKit
import AVFoundation
import Foundation
import MediaPlayer
import Observation

@MainActor
@Observable
final class AudioPlaybackCoordinator {
    static let shared = AudioPlaybackCoordinator()

    var queue: [Track] = DemoSeedTracks.all
    var currentIndex: Int = 0
    var isPlaying: Bool = false
    var currentTime: Double = 0
    var duration: Double = 215
    var playbackRate: Float = 1.0
    var loopMode: LoopMode = .list
    var activeQuality: AudioQuality = .lossless
    var currentLyrics: LyricDocument = LyricsParser.parse(DemoSeedTracks.all[0].inlineLyrics ?? "")
    var isCurrentFavorite: Bool = true
    var currentEnergy: Double = 0.0
    var spectrumBands: [Double] = Array(repeating: 0.12, count: 24)
    var sleepRemainingSeconds: Int? = nil
    var isResolvingSource: Bool = false
    var activeSourceNotice: String? = nil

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

    private var remotePlayer: AVPlayer?
    private var currentAudioFile: AVAudioFile?
    private var seekOffsetSeconds: Double = 0
    private var tickerTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var accumulatedListenMs: Int64 = 0
    private var lastLyricIndex: Int = -1
    private var activeSessionID = UUID()

    var currentTrack: Track {
        guard queue.indices.contains(currentIndex) else { return DemoSeedTracks.all[0] }
        return queue[currentIndex]
    }

    var activeLyricIndex: Int {
        var idx = 0
        for (i, line) in currentLyrics.lines.enumerated() where Int(currentTime * 1000) >= line.startMs {
            idx = i
        }
        return idx
    }

    private init() {
        setupAudioGraph()
        setupSessionAndNotifications()
        setupRemoteCommands()
        Task {
            await loadInitialQueue()
        }
    }

    private func loadInitialQueue() async {
        let favs = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.auditionPlaylistID)
        if !favs.isEmpty {
            queue = favs
        }
        await refreshFavoriteFlag()
        await loadLyricsForCurrent()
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
                self?.currentEnergy = energy
                self?.spectrumBands = capturedBands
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
    func playTrack(_ track: Track, in list: [Track]? = nil) {
        if let list, !list.isEmpty {
            queue = list
        }
        if let idx = queue.firstIndex(where: { $0.id == track.id }) {
            currentIndex = idx
        } else {
            queue.insert(track, at: 0)
            currentIndex = 0
        }
        startCurrentTrack()
    }

    func startCurrentTrack() {
        stopPlaybackEngines()
        let track = currentTrack
        let sessionID = UUID()
        activeSessionID = sessionID
        currentTime = 0
        seekOffsetSeconds = 0
        duration = track.durationSeconds
        activeQuality = track.quality
        isPlaying = true
        isResolvingSource = true
        activeSourceNotice = "正在解析音源..."
        lastLyricIndex = -1

        Task {
            await refreshFavoriteFlag()
            await loadLyricsForCurrent()
            await LibraryDatabase.shared.addSong(track, to: LibraryDatabase.auditionPlaylistID)
            await LibraryDatabase.shared.recordListening(track: track, deltaMillis: 0, playIncrement: 1)

            let resolved = await SourceOrchestrator.shared.resolvePlayableStream(for: track, expectedQuality: AppPreferences.shared.wifiQuality)
            guard activeSessionID == sessionID else { return }
            isResolvingSource = false

            if let resolved {
                activeQuality = resolved.quality
                activeSourceNotice = "\(resolved.sourceLabel) · \(resolved.quality.shortBadge)"
                if resolved.url.isFileURL {
                    startLocalFileEngine(url: resolved.url)
                } else {
                    startRemoteAVPlayer(url: resolved.url, headers: resolved.httpHeaders)
                }
            } else {
                activeSourceNotice = SourceOrchestrator.shared.hasActiveExternalLXSource
                    ? "\(track.sourceLabel) · 未返回可用直链（演示时间轴）"
                    : track.sourceLabel
                RuntimeLog.shared.audio("以演示时间轴模式播放: \(track.title)")
            }
            updateNowPlayingInfo()
            syncLiveActivity()
        }
        startTicker()
    }

    private func startLocalFileEngine(url: URL) {
        do {
            let file = try AVAudioFile(forReading: url)
            currentAudioFile = file
            duration = Double(file.length) / file.fileFormat.sampleRate
            if !engine.isRunning {
                try engine.start()
            }
            playerNode.scheduleFile(file, at: nil)
            playerNode.play()
        } catch {
            RuntimeLog.shared.error("本地音频引擎播放失败: \(error.localizedDescription)")
        }
    }

    private func startRemoteAVPlayer(url: URL, headers: [String: String] = [:]) {
        let options: [String: Any]? = headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)
        let player = AVPlayer(playerItem: item)
        remotePlayer = player
        if isPlaying {
            player.play()
            player.rate = playbackRate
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
        playerNode.stop()
        remotePlayer?.pause()
        remotePlayer = nil
        currentAudioFile = nil
    }

    func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    func play() {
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
        playerNode.pause()
        remotePlayer?.pause()
        tickerTask?.cancel()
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
        let track = currentTrack
        Task {
            if isCurrentFavorite {
                await LibraryDatabase.shared.removeSong(songKey: track.songKey, from: LibraryDatabase.favoritesPlaylistID)
            } else {
                await LibraryDatabase.shared.addSong(track, to: LibraryDatabase.favoritesPlaylistID)
            }
            await refreshFavoriteFlag()
        }
    }

    func refreshFavoriteFlag() async {
        isCurrentFavorite = await LibraryDatabase.shared.isFavorite(songKey: currentTrack.songKey)
    }

    private func loadLyricsForCurrent() async {
        let track = currentTrack
        if let raw = track.inlineLyrics, !raw.isEmpty {
            currentLyrics = LyricsParser.parse(raw, source: .embedded)
            return
        }
        if track.platform.lowercased() == "wy" {
            let mirrors = SourceOrchestrator.shared.activeBundleCloudServers
            if !mirrors.isEmpty,
               let cloudDoc = await LyricsParser.fetchFromCloudMirrors(songID: track.extraMeta["songmid"] ?? track.id, mirrors: mirrors) {
                currentLyrics = cloudDoc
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
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled || !isPlaying { break }
                if let remotePlayer {
                    let t = remotePlayer.currentTime().seconds
                    if t.isFinite && t >= 0 { currentTime = t }
                } else {
                    currentTime += 0.1 * Double(playbackRate)
                }

                // Simulated spectrum motion when playing demo timeline without physical PCM file
                if currentAudioFile == nil && remotePlayer == nil {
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

                accumulatedListenMs += 100
                if accumulatedListenMs >= 5000 {
                    let delta = accumulatedListenMs
                    accumulatedListenMs = 0
                    let t = currentTrack
                    Task { await LibraryDatabase.shared.recordListening(track: t, deltaMillis: delta, playIncrement: 0) }
                }

                let activeIdx = activeLyricIndex
                if activeIdx != lastLyricIndex {
                    lastLyricIndex = activeIdx
                    syncLiveActivity()
                    PiPLyricsController.shared.renderLyricFrame(
                        main: currentLyrics.lines.indices.contains(activeIdx) ? currentLyrics.lines[activeIdx].plainText : currentTrack.title,
                        sub: currentLyrics.lines.indices.contains(activeIdx) ? (currentLyrics.lines[activeIdx].translation ?? currentTrack.artist) : currentTrack.artist
                    )
                }

                if currentTime >= duration {
                    if loopMode == .single {
                        seek(to: 0)
                    } else {
                        next()
                    }
                }
            }
        }
    }

    private func updateNowPlayingInfo() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentTrack.title,
            MPMediaItemPropertyArtist: currentTrack.artist,
            MPMediaItemPropertyAlbumTitle: currentTrack.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackRate : 0.0
        ]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func syncLiveActivity() {
        guard AppPreferences.shared.dynamicIslandLyricsEnabled,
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
