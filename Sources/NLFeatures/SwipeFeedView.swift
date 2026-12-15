import SwiftUI

struct SwipeFeedView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    let onOpenSources: () -> Void

    @State private var feedMode: SwipeFeedMode = .recommended
    @State private var feedLyricMode: LyricVisualMode = .amll
    @State private var feedTracks: [Track] = []
    @State private var isLoadingFeed = false
    @State private var showEQ = false
    @State private var showComments = false
    @State private var showSourceSwitch = false
    @State private var showAddToPlaylist = false

    var body: some View {
        ZStack {
            AmbientMeshBackground(paletteHex: audio.currentTrack.paletteHex, showRings: false, energy: audio.currentEnergy)

            VStack(spacing: 0) {
                topModeBar
                Spacer()
                centerStage
                Spacer()
            }
            .padding(.top, 10)
            .padding(.bottom, 146)
            .padding(.horizontal, 18)

            rightActionRail
        }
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
        .sheet(isPresented: $showComments) { CommentsSheetView(track: audio.currentTrack) }
        .sheet(isPresented: $showSourceSwitch) { SourceSwitchResolverSheet() }
        .sheet(isPresented: $showAddToPlaylist) { AddToPlaylistSheetView(track: audio.currentTrack) }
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
        if !feedTracks.isEmpty && !feedTracks.contains(where: { $0.songKey == audio.currentTrack.songKey }) {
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
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            Button {
                let modes: [LyricVisualMode] = [.amll, .giant, .drop, .star, .jump]
                let idx = ((modes.firstIndex(of: feedLyricMode) ?? 0) + 1) % modes.count
                feedLyricMode = modes[idx]
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
        }
    }

    private var centerStage: some View {
        let idx = audio.activeLyricIndex
        let line = audio.currentLyrics.lines.indices.contains(idx) ? audio.currentLyrics.lines[idx] : nil
        let nextLine = audio.currentLyrics.lines.indices.contains(idx + 1) ? audio.currentLyrics.lines[idx + 1] : nil

        return VStack(alignment: .leading, spacing: 18) {
            ZStack(alignment: .bottomTrailing) {
                AlbumArtworkView(track: audio.currentTrack, cornerRadius: 20)
                    .frame(width: 172, height: 172)
                    .shadow(color: .black.opacity(0.4), radius: 22, y: 12)

                if audio.isResolvingSource || audio.isBuffering || isLoadingFeed {
                    ProgressView()
                        .padding(8)
                        .background(.ultraThinMaterial, in: Circle())
                        .padding(8)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(audio.currentTrack.title)
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(1)
                Text("\(audio.currentTrack.artist) · \(audio.activeQuality.shortBadge)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let notice = audio.activeSourceNotice {
                    Text(notice)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(audio.needsSourceImportPrompt ? Color.accentColor : .secondary)
                        .onTapGesture {
                            if audio.needsSourceImportPrompt { onOpenSources() }
                        }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(line?.plainText ?? audio.currentTrack.title)
                    .font(.system(size: 22, weight: .bold))
                    .lineSpacing(3)
                if let trans = line?.translation {
                    Text(trans)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                } else if let nextText = nextLine?.plainText {
                    Text(nextText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text("\(feedMode.rawValue) · \(feedLyricMode.rawValue)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 10) {
                Button { advanceSwipe(-1) } label: {
                    Label("上一首", systemImage: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .nlLiquidGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)

                Button { audio.togglePlayPause() } label: {
                    Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .nlLiquidGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)

                Button { advanceSwipe(1) } label: {
                    Label("下一首", systemImage: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .nlLiquidGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 52)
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
        }
        .buttonStyle(.plain)
    }
}
