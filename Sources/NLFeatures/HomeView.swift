import SwiftUI

struct HomeView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources

    let onOpenShazam: () -> Void
    let onOpenMine: () -> Void
    var onOpenSources: (() -> Void)? = nil

    @State private var selectedPlatform = "全部平台"
    @State private var selectedCategory = "全部"
    @State private var hotPage = 0
    @State private var layoutMode: HomePlaylistLayout = .grid2
    @State private var dailyOffset = 0
    @State private var localPlaylists: [Playlist] = []
    @State private var hotPlaylists: [Playlist] = []
    @State private var dailyPool: [Track] = []
    @State private var isLoadingFeed = false
    @State private var selectedPlaylist: Playlist?
    @State private var showPlatformPicker = false

    private let hotCategories = ["全部", "华语", "欧美", "日语", "电子", "说唱", "轻音乐"]

    private var visibleDailyTracks: [Track] {
        guard dailyPool.count > 5 else { return dailyPool }
        let start = (dailyOffset * 5) % dailyPool.count
        var slice: [Track] = []
        for idx in 0..<5 {
            slice.append(dailyPool[(start + idx) % dailyPool.count])
        }
        return slice
    }

    private var displayPlaylists: [Playlist] {
        if selectedPlatform == "本地与NAS" || selectedPlatform == "Navidrome" || selectedPlatform == "WebDAV" {
            return localPlaylists.isEmpty ? hotPlaylists : localPlaylists
        }
        return hotPlaylists.isEmpty ? localPlaylists : hotPlaylists
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                headerBar
                sourceStatusBanner
                coverFlowSection
                dailyRecommendSection
                chartsSection
                hotPlaylistsSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 150)
        }
        .refreshable {
            await loadHomeData(forceRefresh: true)
        }
        .task {
            await loadHomeData(forceRefresh: false)
        }
        .sheet(item: $selectedPlaylist) { pl in
            PlaylistDetailSheetView(playlist: pl)
        }
        .confirmationDialog("选择平台来源", isPresented: $showPlatformPicker) {
            let extra = sources.activeExternalChannels.map { $0.uppercased() }
            ForEach(["全部平台", "本地与NAS", "Navidrome", "WebDAV"] + extra, id: \.self) { p in
                Button(p) {
                    selectedPlatform = p
                    Task { await applyPlatformSelection(p) }
                }
            }
        }
    }

    private func loadHomeData(forceRefresh: Bool) async {
        localPlaylists = await LibraryDatabase.shared.fetchPlaylists()
        if !forceRefresh && !hotPlaylists.isEmpty { return }

        isLoadingFeed = true
        async let fetchedHot = CloudCatalogSearchService.fetchHotPlaylists(category: selectedCategory, limit: 12, offset: hotPage * 12)
        async let fetchedDaily = CloudCatalogSearchService.fetchPlaylistDetail(wyPlaylistID: "3778678", limit: 30)

        let (hot, daily) = await (fetchedHot, fetchedDaily)
        if !hot.isEmpty {
            hotPlaylists = hot
        }
        if let daily, !daily.tracks.isEmpty {
            dailyPool = daily.tracks
        }
        isLoadingFeed = false
    }

    private func loadHotPlaylistsOnly() async {
        isLoadingFeed = true
        let hot = await CloudCatalogSearchService.fetchHotPlaylists(category: selectedCategory, limit: 12, offset: hotPage * 12)
        if !hot.isEmpty {
            hotPlaylists = hot
        }
        isLoadingFeed = false
    }

    private func applyPlatformSelection(_ platform: String) async {
        let lower = platform.lowercased()
        if ["wy", "kw", "kg", "tx", "mg"].contains(lower) {
            isLoadingFeed = true
            let list = await CloudCatalogSearchService.search(query: "热门", channels: [lower], limitPerChannel: 15)
            if !list.isEmpty {
                dailyPool = list
                dailyOffset = 0
            }
            isLoadingFeed = false
        } else if platform == "本地与NAS" {
            let locals = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.localPlaylistID)
            if !locals.isEmpty {
                dailyPool = locals
                dailyOffset = 0
            }
        } else {
            await loadHomeData(forceRefresh: true)
        }
    }

    private func coverTrack(for playlist: Playlist) -> Track {
        Track(
            id: playlist.id,
            title: playlist.name,
            artist: playlist.platform,
            album: "",
            durationMs: 0,
            platform: playlist.platform,
            sourceID: "",
            sourceLabel: playlist.platform,
            quality: .lossless,
            streamURL: nil,
            coverURL: playlist.coverURL.isEmpty ? nil : playlist.coverURL,
            localBookmarkData: nil,
            paletteHex: ["#1E3A5F", "#4B3B6B", "#8ECAE6"],
            inlineLyrics: nil
        )
    }

    private var headerBar: some View {
        HStack {
            Text("首页")
                .font(.system(size: 32, weight: .bold))
            if isLoadingFeed {
                ProgressView()
                    .controlSize(.small)
                    .padding(.leading, 4)
            }
            Spacer()
            Button {
                showPlatformPicker = true
            } label: {
                HStack(spacing: 4) {
                    Text(selectedPlatform)
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                }
                .padding(.horizontal, 11)
                .frame(height: 32)
                .contentShape(Capsule())
                .nlLiquidGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)

            Button(action: onOpenShazam) {
                Image(systemName: "waveform.badge.magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.snappy) { layoutMode = layoutMode.next() }
            } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
        }
    }

    private var sourceStatusBanner: some View {
        Button {
            onOpenSources?()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: sources.hasActiveExternalLXSource ? "checkmark.seal.fill" : "puzzlepiece.extension")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(sources.hasActiveExternalLXSource ? Color.green : Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    if let first = sources.externalLXScripts.first {
                        Text("已装载免登录解析 · \(first.name)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("已激活通道：\(sources.activeExternalChannels.map { $0.uppercased() }.joined(separator: " / ")) · 点此管理或测速")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text("未导入外部音源 · 点此导入 .json / .js 解锁免登录解析")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text("支持 lx-userapi-v2 JSON 音源包与自定义 JS，自动跨平台优选换源")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var coverFlowSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("歌单封面流").font(.system(size: 18, weight: .bold))
                Spacer()
                Button("全部歌单", action: onOpenMine)
                    .font(.system(size: 13, weight: .semibold))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(displayPlaylists.prefix(8)) { pl in
                        Button {
                            selectedPlaylist = pl
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                AlbumArtworkView(track: coverTrack(for: pl), cornerRadius: 22)
                                    .frame(width: 172, height: 172)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.name).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                                    Text("\(pl.platform) · \(pl.trackCount) 首").font(.system(size: 11)).foregroundStyle(.white.opacity(0.84))
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    LinearGradient(colors: [.clear, .black.opacity(0.76)], startPoint: .top, endPoint: .bottom)
                                )
                            }
                            .frame(width: 172, height: 172)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .strokeBorder(.white.opacity(0.22), lineWidth: 0.5)
                                    .allowsHitTesting(false)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var dailyRecommendSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("每日推荐").font(.system(size: 18, weight: .bold))
                Spacer()
                if dailyPool.count > 5 {
                    Button("换一批") {
                        withAnimation(.snappy) { dailyOffset += 1 }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 8)
                }
                if !visibleDailyTracks.isEmpty {
                    Button("播放全部") {
                        if let first = visibleDailyTracks.first {
                            audio.playTrack(first, in: dailyPool)
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                }
            }

            NLInsetGroup {
                if visibleDailyTracks.isEmpty {
                    HStack(spacing: 10) {
                        if isLoadingFeed {
                            ProgressView().controlSize(.small)
                            Text("正在从云端曲库加载每日推荐...")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(.secondary)
                            Text("暂无推荐曲目，下拉刷新或点击重新加载")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("加载") {
                                Task { await loadHomeData(forceRefresh: true) }
                            }
                            .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
                } else {
                    ForEach(visibleDailyTracks) { track in
                        Button {
                            audio.playTrack(track, in: dailyPool)
                        } label: {
                            HStack(spacing: 11) {
                                AlbumArtworkView(track: track, cornerRadius: 10)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(audio.hasActiveTrack && audio.currentTrack.songKey == track.songKey ? Color.accentColor : .primary)
                                        .lineLimit(1)
                                    Text("\(track.artist) · \(track.album.isEmpty ? track.sourceLabel : track.album)")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(track.quality.shortBadge)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(.secondary.opacity(0.16), in: RoundedRectangle(cornerRadius: 5))
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var chartsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("音乐排行榜 (\(CloudCatalogSearchService.builtinCharts.count))").font(.system(size: 18, weight: .bold))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(CloudCatalogSearchService.builtinCharts, id: \.id) { chart in
                        Button {
                            selectedPlaylist = Playlist(
                                id: "cloud_wy_\(chart.id)",
                                name: chart.name,
                                platform: "网易云榜单",
                                coverURL: "",
                                trackCount: 100
                            )
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                EditorialCoverPlaceholder(
                                    track: Track(
                                        id: chart.id, title: chart.name, artist: chart.desc, album: "",
                                        durationMs: 0, platform: "TOP CHART", sourceID: "", sourceLabel: "",
                                        quality: .lossless, streamURL: nil, coverURL: nil, localBookmarkData: nil,
                                        paletteHex: chart.palette, inlineLyrics: nil
                                    )
                                )
                                .frame(width: 132, height: 132)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                Text(chart.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                                Text(chart.desc).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 132, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var hotPlaylistsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("热门歌单").font(.system(size: 18, weight: .bold))
                Spacer()
                Text(layoutMode.rawValue)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(hotCategories, id: \.self) { cat in
                        Button {
                            selectedCategory = cat
                            hotPage = 0
                            Task { await loadHotPlaylistsOnly() }
                        } label: {
                            Text(cat)
                                .font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(selectedCategory == cat ? Color.accentColor : Color.secondary.opacity(0.14), in: Capsule())
                                .foregroundStyle(selectedCategory == cat ? .white : .primary)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if layoutMode == .list {
                NLInsetGroup {
                    ForEach(displayPlaylists) { pl in
                        Button { selectedPlaylist = pl } label: {
                            HStack(spacing: 12) {
                                AlbumArtworkView(track: coverTrack(for: pl), cornerRadius: 10).frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                                    Text("\(pl.platform) · \(pl.trackCount) 首").font(.system(size: 11.5)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: layoutMode == .grid3 ? 3 : 2)
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(displayPlaylists) { pl in
                        Button { selectedPlaylist = pl } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                AlbumArtworkView(track: coverTrack(for: pl), cornerRadius: 16)
                                    .aspectRatio(1, contentMode: .fit)
                                Text(pl.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                                Text("\(pl.platform) · \(pl.trackCount) 首").font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Button("上一页") {
                    guard hotPage > 0 else { return }
                    hotPage -= 1
                    Task { await loadHotPlaylistsOnly() }
                }
                .disabled(hotPage == 0)
                Spacer()
                Text("第 \(hotPage + 1) 页")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("下一页") {
                    hotPage += 1
                    Task { await loadHotPlaylistsOnly() }
                }
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.top, 4)
        }
    }
}
