import SwiftUI
import UniformTypeIdentifiers

struct MineView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources

    @State private var segment = 0 // 0: 我的歌单, 1: 音乐平台账号歌单
    @State private var playlists: [Playlist] = []
    @State private var selectedPlaylist: Playlist?
    @State private var coreListTitle: String?
    @State private var coreListTracks: [Track] = []
    @State private var showRecordWall = false
    @State private var showFolderPicker = false
    @State private var showImportOnline = false
    @State private var importLinkText = "lxmusic://songlist/play/wy/19723756"

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                headerBar
                recordWallBanner
                coreQuickCards
                playlistSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 150)
        }
        .task { await reload() }
        .sheet(isPresented: $showRecordWall) { RecordWallSheetView() }
        .sheet(item: $selectedPlaylist) { pl in PlaylistDetailSheetView(playlist: pl) }
        .sheet(isPresented: Binding(get: { coreListTitle != nil }, set: { if !$0 { coreListTitle = nil } })) {
            TrackListSheetView(title: coreListTitle ?? "", tracks: coreListTracks)
        }
        .sheet(isPresented: $showImportOnline) {
            NavigationStack {
                Form {
                    Section("公开歌单链接 / lxmusic:// 协议") {
                        TextField("输入歌单链接或编号", text: $importLinkText)
                    }
                    Button("导入为本地歌单") {
                        Task {
                            let pl = Playlist(id: "imp_\(Int(Date().timeIntervalSince1970))", name: "导入歌单 \(playlists.count + 1)", platform: "LOCAL", coverURL: "")
                            await LibraryDatabase.shared.upsertPlaylist(pl)
                            await reload()
                            showImportOnline = false
                        }
                    }
                }
                .navigationTitle("导入在线歌单")
            }
        }
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let folderURL) = result {
                Task {
                    _ = await sources.scanLocalFolder(folderURL)
                    await reload()
                }
            }
        }
    }

    private var headerBar: some View {
        HStack {
            Text("我的").font(.system(size: 32, weight: .bold))
            Spacer()
            Button { showFolderPicker = true } label: {
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)

            Button { showImportOnline = true } label: {
                Image(systemName: "link")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                Task {
                    let pl = Playlist(id: "pl_\(Int(Date().timeIntervalSince1970))", name: "新建歌单 \(playlists.count + 1)", platform: "LOCAL", coverURL: "")
                    await LibraryDatabase.shared.upsertPlaylist(pl)
                    await reload()
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
        }
    }

    private var recordWallBanner: some View {
        Button { showRecordWall = true } label: {
            HStack(spacing: 14) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 2), GridItem(.flexible(), spacing: 2)], spacing: 2) {
                    ForEach(DemoSeedTracks.all.prefix(4)) { t in
                        AlbumArtworkView(track: t, cornerRadius: 4)
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 4) {
                    Text("我的唱片墙").font(.system(size: 16, weight: .bold)).foregroundStyle(.primary)
                    Text("聆听珍藏 · 生成拼贴海报与壁纸").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(14)
            .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var coreQuickCards: some View {
        HStack(spacing: 10) {
            quickCard(title: "我的收藏", sub: "点击查看", icon: "heart.fill", color: .red) {
                Task {
                    coreListTracks = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.favoritesPlaylistID)
                    coreListTitle = "我的收藏"
                }
            }
            quickCard(title: "试听列表", sub: "最多 100 首", icon: "music.note", color: .indigo) {
                Task {
                    coreListTracks = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.auditionPlaylistID)
                    coreListTitle = "试听列表"
                }
            }
            quickCard(title: "本地与NAS", sub: "扫描离线曲库", icon: "folder.fill", color: .green) {
                Task {
                    coreListTracks = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.localPlaylistID)
                    coreListTitle = "本地与 NAS 音乐"
                }
            }
        }
    }

    private func quickCard(title: String, sub: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                NLSFBadge(systemName: icon, color: color)
                Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(.primary)
                Text(sub).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var playlistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("歌单分类", selection: $segment) {
                Text("我的歌单").tag(0)
                Text("音乐平台账号歌单").tag(1)
            }
            .pickerStyle(.segmented)

            let filtered = segment == 1 ? playlists.filter(\.isAccountSynced) : playlists
            NLInsetGroup {
                ForEach(filtered) { pl in
                    Button { selectedPlaylist = pl } label: {
                        HStack(spacing: 12) {
                            AlbumArtworkView(track: nil, cornerRadius: 10).frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pl.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.primary)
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
        }
    }

    private func reload() async {
        playlists = await LibraryDatabase.shared.fetchPlaylists()
    }
}
