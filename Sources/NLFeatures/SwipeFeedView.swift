import SwiftUI

struct SwipeFeedView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(AppPreferences.self) private var prefs
    let onOpenSources: () -> Void

    @State private var feedMode: SwipeFeedMode = .recommended
    @State private var feedTracks: [Track] = []
    @State private var isLoadingFeed = false
    @State private var showEQ = false
    @State private var showComments = false
    @State private var showSourceSwitch = false
    @State private var showAddToPlaylist = false
    @State private var showSwipeAnimSettings = false

    private var displayedTrack: Track {
        if audio.hasActiveTrack { return audio.currentTrack }
        return feedTracks.first ?? .idlePlaceholder
    }

    var body: some View {
        ZStack {
            AmbientMeshBackground(
                paletteHex: displayedTrack.paletteHex,
                showRings: prefs.playerBackgroundStyle == .rings,
                energy: audio.currentEnergy,
                backgroundStyle: prefs.playerBackgroundStyle
            )

            VStack(spacing: 12) {
                topModeBar
                centerHeader
                liveSwipeLyricStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                playbackActionBar
            }
            .padding(.top, 10)
            .padding(.bottom, 146)
            .padding(.horizontal, 18)

            rightActionRail
        }
        .onAppear { audio.beginVisualizerObservation() }
        .onDisappear { audio.endVisualizerObservation() }
        .task {
            if feedTracks.isEmpty {
                await loadFeed(for: feedMode, autoPlay: false)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 36)
                .onEnded { value in
                    if value.translation.height < -40 { advanceSwipe(1) }
                    else if value.translation.height > 40 { advanceSwipe(-1) }
                }
        )
        .sheet(isPresented: $showEQ) { EqualizerSheetView() }
        .sheet(isPresented: $showComments) { CommentsSheetView(track: displayedTrack) }
        .sheet(isPresented: $showSourceSwitch) { SourceSwitchResolverSheet() }
        .sheet(isPresented: $showAddToPlaylist) { AddToPlaylistSheetView(track: displayedTrack) }
        .sheet(isPresented: $showSwipeAnimSettings) { SwipeAnimationSettingsSheet() }
    }

    private func loadFeed(for mode: SwipeFeedMode, autoPlay: Bool) async {
        isLoadingFeed = true
        defer { isLoadingFeed = false }

        var loaded: [Track] = []
        switch mode {
        case .recommended:
            loaded = (await CloudCatalogSearchService.fetchPlaylistDetail(wyPlaylistID: "3778678", limit: 30))?.tracks.shuffled() ?? []
        case .fresh:
            loaded = (await CloudCatalogSearchService.fetchPlaylistDetail(wyPlaylistID: "3779629", limit: 30))?.tracks ?? []
        case .familiar:
            let favs = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.favoritesPlaylistID)
            loaded = favs.count >= 3 ? favs.shuffled() : ((await CloudCatalogSearchService.fetchPlaylistDetail(wyPlaylistID: "19723756", limit: 30))?.tracks ?? favs)
        case .scene:
            loaded = (await CloudCatalogSearchService.fetchPlaylistDetail(wyPlaylistID: "19723756", limit: 30))?.tracks ?? []
        }

        if !loaded.isEmpty {
            feedTracks = loaded
            if autoPlay, let first = loaded.first {
                audio.playTrack(first, in: loaded)
            }
        }
    }

    private func advanceSwipe(_ delta: Int) {
        if !feedTracks.isEmpty && (!audio.hasActiveTrack || !feedTracks.contains(where: { $0.songKey == audio.currentTrack.songKey })) {
            audio.playTrack(feedTracks[0], in: feedTracks)
            return
        }
        if delta > 0 { audio.next() } else { audio.previous() }
    }

    private var topModeBar: some View {
        HStack {
            HStack(spacing: 14) {
                ForEach(SwipeFeedMode.allCases) { mode in
                    Button {
                        feedMode = mode
                        Task { await loadFeed(for: mode, autoPlay: true) }
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 13.5, weight: feedMode == mode ? .bold : .medium))
                            .foregroundStyle(feedMode == mode ? .primary : .secondary)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            Button {
                showSwipeAnimSettings = true
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
        }
    }

    private var centerHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                AlbumArtworkView(track: displayedTrack, cornerRadius: 16)
                    .frame(width: 82, height: 82)
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)

                if audio.isResolvingSource || audio.isBuffering || isLoadingFeed {
                    ProgressView()
                        .padding(6)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(displayedTrack.title)
                    .font(.system(size: 18, weight: .bold))
                    .lineLimit(1)
                Text("\(displayedTrack.artist) · \(audio.hasActiveTrack ? audio.activeQuality.shortBadge : displayedTrack.quality.shortBadge)")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let notice = audio.activeSourceNotice {
                    Text(notice)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(audio.needsSourceImportPrompt ? Color.accentColor : .secondary)
                        .lineLimit(1)
                        .onTapGesture {
                            if audio.needsSourceImportPrompt { onOpenSources() }
                        }
                }
            }
            Spacer(minLength: 48)
        }
    }

    @ViewBuilder
    private var liveSwipeLyricStage: some View {
        let mode = prefs.swipeLyricMode == .cover ? .amll : prefs.swipeLyricMode
        LyricsStageRouterView(
            mode: mode,
            audio: audio,
            prefs: prefs,
            onTapCoverLyrics: {},
            onOpenArtist: {}
        )
        .padding(.trailing, 46)
    }

    private var playbackActionBar: some View {
        HStack(spacing: 10) {
            Button { advanceSwipe(-1) } label: {
                Label("上一首", systemImage: "chevron.up")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentShape(Capsule())
                    .nlLiquidGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                if !audio.hasActiveTrack, let first = feedTracks.first {
                    audio.playTrack(first, in: feedTracks)
                } else {
                    audio.togglePlayPause()
                }
            } label: {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .contentShape(Capsule())
                    .nlLiquidGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)

            Button { advanceSwipe(1) } label: {
                Label("下一首", systemImage: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .contentShape(Capsule())
                    .nlLiquidGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            Spacer()
        }
    }

    private var rightActionRail: some View {
        VStack {
            Spacer()
            VStack(spacing: 13) {
                railButton(
                    icon: audio.isCurrentFavorite ? "heart.fill" : "heart",
                    tint: audio.isCurrentFavorite ? .red : .primary,
                    label: "收藏",
                    action: audio.toggleFavoriteCurrent
                )
                railButton(icon: "text.badge.plus", tint: .primary, label: "歌单") { showAddToPlaylist = true }
                railButton(icon: "bubble.left", tint: .primary, label: "评论") { showComments = true }
                railButton(icon: "arrow.triangle.swap", tint: .primary, label: "换源") { showSourceSwitch = true }
                railButton(icon: "slider.horizontal.3", tint: .primary, label: "音效") { showEQ = true }
            }
            .padding(.trailing, 14)
            .padding(.bottom, 166)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func railButton(icon: String, tint: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .nlLiquidGlass(in: Circle(), interactive: true)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SwipeAnimationSettingsSheet: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss

    private let swipeModes: [LyricVisualMode] = [.amll, .giant, .drop, .star, .jump]

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                Section("刷歌专属歌词动效（独立保存）") {
                    Picker("动效模式", selection: $bPrefs.swipeLyricMode) {
                        ForEach(swipeModes) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                }
                Section("外观沿用播放页配置") {
                    VStack(alignment: .leading) {
                        Text("歌词字号：\(Int(prefs.lyricFontSize)) pt")
                        Slider(value: $bPrefs.lyricFontSize, in: 18...34, step: 1)
                    }
                    Toggle("显示歌词翻译", isOn: $bPrefs.showLyricTranslation)
                    Toggle("显示歌词罗马音", isOn: $bPrefs.showLyricRomanization)
                }
            }
            .navigationTitle("刷歌动画设置")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}
