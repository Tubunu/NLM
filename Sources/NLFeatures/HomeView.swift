import SwiftUI

struct HomeView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources

    let onOpenShazam: () -> Void
    let onOpenMine: () -> Void
    var onOpenSources: (() -> Void)? = nil

    @State private var selectedPlatform = "全部平台"
    @State private var layoutMode: HomePlaylistLayout = .grid2
    @State private var hotPage = 0
    @State private var playlists: [Playlist] = []
    @State private var selectedPlaylist: Playlist?
    @State private var showPlatformPicker = false

    private let charts: [(name: String, desc: String, palette: [String])] = [
        ("飙升榜", "今日热度 Top 50", ["#5B1E28", "#291218", "#E06D7D"]),
        ("热歌榜", "全网高口碑循环", ["#27293D", "#181924", "#9A9CEA"]),
        ("新歌榜", "本周独立发行", ["#1A383A", "#0F2224", "#7BC6B7"]),
        ("原创榜", "独立音乐人精选", ["#3B2E5A", "#1C152B", "#C084FC"]),
        ("纯音乐榜", "氛围与古典选辑", ["#35312C", "#1D1B18", "#D6C3A5"])
    ]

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
        .task {
            playlists = await LibraryDatabase.shared.fetchPlaylists()
        }
        .sheet(item: $selectedPlaylist) { pl in
            PlaylistDetailSheetView(playlist: pl)
        }
        .confirmationDialog("选择平台来源", isPresented: $showPlatformPicker) {
            let extra = sources.activeExternalChannels.map { $0.uppercased() }
            ForEach(["全部平台", "本地与NAS", "Navidrome", "WebDAV"] + extra, id: \.self) { p in
                Button(p) { selectedPlatform = p }
            }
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
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var headerBar: some View {
        HStack {
            Text("首页")
                .font(.system(size: 32, weight: .bold))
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
                .nlLiquidGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)

            Button(action: onOpenShazam) {
                Image(systemName: "waveform.badge.magnifyingglass")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.snappy) { layoutMode = layoutMode.next() }
            } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
        }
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
                HStack(spacing: 12) {
                    ForEach(playlists) { pl in
                        Button {
                            selectedPlaylist = pl
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                EditorialCoverPlaceholder(
                                    track: Track(
                                        id: pl.id, title: pl.name, artist: pl.platform, album: "",
                                        durationMs: 0, platform: pl.platform, sourceID: "", sourceLabel: "",
                                        quality: .lossless, streamURL: nil, coverURL: nil, localBookmarkData: nil,
                                        paletteHex: ["#1E3A5F", "#4B3B6B", "#8ECAE6"], inlineLyrics: nil
                                    )
                                )
                                .frame(width: 172, height: 172)
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.name).font(.system(size: 13, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                                    Text("\(pl.platform) · \(pl.trackCount) 首").font(.system(size: 11)).foregroundStyle(.white.opacity(0.75))
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.ultraThinMaterial)
                            }
                            .frame(width: 172, height: 172)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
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
                Button("播放全部") {
                    if let first = DemoSeedTracks.all.first {
                        audio.playTrack(first, in: DemoSeedTracks.all)
                    }
                }
                .font(.system(size: 13, weight: .semibold))
            }

            NLInsetGroup {
                ForEach(DemoSeedTracks.all) { track in
                    Button {
                        audio.playTrack(track, in: DemoSeedTracks.all)
                    } label: {
                        HStack(spacing: 11) {
                            AlbumArtworkView(track: track, cornerRadius: 10)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(audio.currentTrack.id == track.id ? Color.accentColor : .primary)
                                    .lineLimit(1)
                                Text("\(track.artist) · \(track.album)")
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
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var chartsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("音乐排行榜").font(.system(size: 18, weight: .bold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(charts, id: \.name) { chart in
                        Button {
                            selectedPlaylist = Playlist(id: "chart_\(chart.name)", name: chart.name, platform: "榜单", coverURL: "", trackCount: DemoSeedTracks.all.count)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                EditorialCoverPlaceholder(
                                    track: Track(
                                        id: chart.name, title: chart.name, artist: chart.desc, album: "",
                                        durationMs: 0, platform: "CHART", sourceID: "", sourceLabel: "",
                                        quality: .lossless, streamURL: nil, coverURL: nil, localBookmarkData: nil,
                                        paletteHex: chart.palette, inlineLyrics: nil
                                    )
                                )
                                .frame(width: 132, height: 132)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                Text(chart.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                                Text(chart.desc).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            .frame(width: 132)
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

            if layoutMode == .list {
                NLInsetGroup {
                    ForEach(playlists) { pl in
                        Button { selectedPlaylist = pl } label: {
                            HStack(spacing: 12) {
                                AlbumArtworkView(track: nil, cornerRadius: 10).frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary)
                                    Text("\(pl.platform) · \(pl.trackCount) 首").font(.system(size: 11.5)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: layoutMode == .grid3 ? 3 : 2)
                LazyVGrid(columns: cols, spacing: 12) {
                    ForEach(playlists) { pl in
                        Button { selectedPlaylist = pl } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                AlbumArtworkView(track: nil, cornerRadius: 16)
                                    .aspectRatio(1, contentMode: .fit)
                                Text(pl.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
                                Text("\(pl.platform) · \(pl.trackCount) 首").font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
