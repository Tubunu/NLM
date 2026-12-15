import SwiftUI
import UIKit

struct FullPlayerView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss

    @State private var visualMode: LyricVisualMode = .cover
    @State private var showEQ = false
    @State private var showQueue = false
    @State private var showComments = false
    @State private var showSleep = false
    @State private var showSourceSwitch = false
    @State private var showQualityPicker = false
    @State private var showArtistSheet = false
    @State private var showAlbumSheet = false
    @State private var showAddToPlaylist = false
    @State private var showSourceSettings = false
    @State private var showLyricSettings = false
    @State private var isScrubbing = false
    @State private var scrubValue: Double = 0

    var body: some View {
        ZStack {
            AmbientMeshBackground(
                paletteHex: audio.currentTrack.paletteHex,
                showRings: prefs.showAlbumRings,
                energy: audio.currentEnergy,
                backgroundStyle: prefs.playerBackgroundStyle
            )

            VStack(spacing: 12) {
                topBar
                modeSwitcher
                LyricsStageRouterView(
                    mode: visualMode,
                    audio: audio,
                    prefs: prefs,
                    onTapCoverLyrics: {
                        withAnimation(.spring) { visualMode = .amll }
                    },
                    onOpenArtist: {
                        let albId = audio.currentTrack.extraMeta["albumId"] ?? ""
                        if !albId.isEmpty && albId.allSatisfy(\.isNumber) {
                            showAlbumSheet = true
                        } else {
                            showArtistSheet = true
                        }
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let toast = audio.playbackStatusToast {
                    HStack(spacing: 8) {
                        Text(toast)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                        if audio.needsSourceImportPrompt {
                            Button("导入") {
                                showSourceSettings = true
                            }
                            .font(.system(size: 11.5, weight: .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.accentColor, in: Capsule())
                            .foregroundStyle(.white)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .nlLiquidGlass(in: Capsule(), interactive: true)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                bottomControls
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 20)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = prefs.keepScreenAwakeInPlayer
            audio.beginVisualizerObservation()
        }
        .onChange(of: prefs.keepScreenAwakeInPlayer) { _, newVal in
            UIApplication.shared.isIdleTimerDisabled = newVal
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            audio.endVisualizerObservation()
        }
        .sheet(isPresented: $showEQ) { EqualizerSheetView() }
        .sheet(isPresented: $showQueue) { QueueSheetView() }
        .sheet(isPresented: $showComments) { CommentsSheetView(track: audio.currentTrack) }
        .sheet(isPresented: $showSleep) { SleepTimerSheetView() }
        .sheet(isPresented: $showSourceSwitch) { SourceSwitchResolverSheet() }
        .sheet(isPresented: $showQualityPicker) { QualityPickerSheetView() }
        .sheet(isPresented: $showAddToPlaylist) { AddToPlaylistSheetView(track: audio.currentTrack) }
        .sheet(isPresented: $showSourceSettings) { SourceSettingsView() }
        .sheet(isPresented: $showLyricSettings) { LyricSettingsSheetView() }
        .sheet(isPresented: $showArtistSheet) {
            ArtistTracksSheetView(artistName: audio.currentTrack.artist)
        }
        .sheet(isPresented: $showAlbumSheet) {
            AlbumDetailSheetView(
                albumID: audio.currentTrack.extraMeta["albumId"] ?? "",
                albumName: audio.currentTrack.album,
                artistName: audio.currentTrack.artist
            )
        }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 34, height: 34)
            }
            Spacer()
            Button {
                if audio.needsSourceImportPrompt {
                    showSourceSettings = true
                } else {
                    showSourceSwitch = true
                }
            } label: {
                HStack(spacing: 6) {
                    if audio.isResolvingSource || audio.isBuffering {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white)
                    }
                    Text(audio.activeSourceNotice ?? audio.currentTrack.sourceLabel)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .contentShape(Capsule())
                .nlLiquidGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            Spacer()
            Menu {
                Button { prefs.showAlbumRings.toggle() } label: {
                    Label(prefs.showAlbumRings ? "关闭年轮扩散" : "开启年轮扩散", systemImage: "circle.circle")
                }
                Button { prefs.lyricOffsetMs -= 500; audio.showToast("歌词提前 0.5 秒") } label: {
                    Label("歌词提前 0.5s", systemImage: "backward.frame")
                }
                Button { prefs.lyricOffsetMs += 500; audio.showToast("歌词延后 0.5 秒") } label: {
                    Label("歌词延后 0.5s", systemImage: "forward.frame")
                }
                Button { Task { await audio.refreshLyrics() } } label: {
                    Label("重新检索歌词", systemImage: "arrow.clockwise")
                }
                Button { showArtistSheet = true } label: {
                    Label("查看歌手作品", systemImage: "person.wave.2")
                }
                Button { showLyricSettings = true } label: {
                    Label("歌词与动效设置", systemImage: "slider.horizontal.3")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 34, height: 34)
            }
        }
    }

    private var modeSwitcher: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(LyricVisualMode.allCases) { mode in
                    Button {
                        withAnimation(.snappy) { visualMode = mode }
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(visualMode == mode ? .white : .white.opacity(0.62))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(visualMode == mode ? .white.opacity(0.22) : .clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(.white.opacity(0.10), in: Capsule())
        }
    }

    private var bottomControls: some View {
        VStack(spacing: 12) {
            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubValue : audio.currentTime },
                    set: { scrubValue = $0 }
                ),
                in: 0...max(1, audio.duration),
                onEditingChanged: { editing in
                    isScrubbing = editing
                    if !editing { audio.seek(to: scrubValue) }
                }
            )
            .tint(.white)

            HStack {
                Text(formatTime(isScrubbing ? scrubValue : audio.currentTime))
                Spacer()
                Button { showQualityPicker = true } label: {
                    Text(audio.activeQuality.shortBadge)
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                Spacer()
                Text(formatTime(audio.duration))
            }
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.white.opacity(0.65))

            HStack {
                Button { audio.loopMode = audio.loopMode.next() } label: {
                    Image(systemName: audio.loopMode.sfSymbol)
                        .font(.system(size: 19))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                Button { audio.previous() } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(.white)
                }
                Spacer()
                Button { audio.togglePlayPause() } label: {
                    Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 36))
                        .foregroundStyle(.white)
                        .frame(width: 56, height: 56)
                }
                Spacer()
                Button { audio.next() } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(.white)
                }
                Spacer()
                Button { showQueue = true } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 20))
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            .padding(.horizontal, 8)

            HStack {
                Button { showAddToPlaylist = true } label: {
                    Image(systemName: "text.badge.plus")
                }
                Spacer()
                Button { showEQ = true } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                Spacer()
                Button { showComments = true } label: {
                    Image(systemName: "bubble.left")
                }
                Spacer()
                Button {
                    let speeds: [Float] = [1.0, 1.25, 1.5, 0.75]
                    let nextIdx = ((speeds.firstIndex(of: audio.playbackRate) ?? 0) + 1) % speeds.count
                    audio.setSpeed(speeds[nextIdx])
                } label: {
                    Text(String(format: "%.2gx", audio.playbackRate))
                        .font(.system(size: 13, weight: .bold))
                }
                Spacer()
                Button { showSleep = true } label: {
                    Image(systemName: "clock")
                }
                Spacer()
                Button {
                    Task {
                        if let resolved = await SourceOrchestrator.shared.resolvePlayableStream(for: audio.currentTrack, expectedQuality: audio.activeQuality) {
                            let lrc = audio.currentLyrics.lines.map(\.plainText).joined(separator: "\n")
                            DownloadManager.shared.enqueue(track: audio.currentTrack, resolvedURL: resolved.url, quality: resolved.quality, lyrics: lrc, headers: resolved.httpHeaders)
                            audio.showToast("已开始下载：\(audio.currentTrack.title) (\(resolved.quality.shortBadge))")
                        } else {
                            audio.showToast("当前歌曲暂无可下载直链")
                        }
                    }
                } label: {
                    Image(systemName: "arrow.down.circle")
                }
            }
            .font(.system(size: 18))
            .foregroundStyle(.white.opacity(0.82))
            .padding(.horizontal, 12)
        }
    }

    private func formatTime(_ sec: Double) -> String {
        let s = max(0, Int(sec))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
