import SwiftUI
import UniformTypeIdentifiers

struct MineView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(DownloadManager.self) private var downloads

    @State private var segment = 0 // 0: 我的歌单, 1: 音乐平台账号歌单
    @State private var playlists: [Playlist] = []
    @State private var wallPreviewTracks: [Track] = []
    @State private var favCount = 0
    @State private var audCount = 0
    @State private var localCount = 0
    @State private var selectedPlaylist: Playlist?
    @State private var coreListTitle: String?
    @State private var coreListTracks: [Track] = []
    @State private var showRecordWall = false
    @State private var showDownloadsSheet = false
    @State private var showFolderPicker = false
    @State private var showAudioFilesPicker = false
    @State private var showImportOnline = false
    @State private var showCreateAlert = false
    @State private var newPlaylistName = ""
    @State private var importLinkText = "lxmusic://songlist/play/wy/19723756"
    @State private var isImportingOnline = false
    @State private var importError: String?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                headerBar
                recordWallBanner
                coreQuickCards
                downloadEntryBanner
                playlistSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 150)
        }
        .refreshable { await reload() }
        .task { await reload() }
        .sheet(isPresented: $showRecordWall) { RecordWallSheetView() }
        .sheet(isPresented: $showDownloadsSheet) { DownloadTasksSheetView() }
        .sheet(item: $selectedPlaylist, onDismiss: { Task { await reload() } }) { pl in
            PlaylistDetailSheetView(playlist: pl)
        }
        .sheet(isPresented: Binding(get: { coreListTitle != nil }, set: { if !$0 { coreListTitle = nil } })) {
            TrackListSheetView(title: coreListTitle ?? "", tracks: coreListTracks)
        }
        .sheet(isPresented: $showImportOnline) {
            NavigationStack {
                Form {
                    Section("网易云歌单链接 / lxmusic:// 协议 / ID") {
                        TextField("输入歌单链接、lxmusic:// 或纯数字 ID", text: $importLinkText)
                            .textInputAutocapitalization(.never)
                        Text("例如：19723756 或 lxmusic://songlist/play/wy/19723756")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let importError {
                        Text(importError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    Button {
                        Task { await performImportOnlinePlaylist() }
                    } label: {
                        HStack {
                            if isImportingOnline { ProgressView().padding(.trailing, 6) }
                            Text(isImportingOnline ? "正在获取歌单曲目..." : "解析并导入到本地歌单")
                        }
                    }
                    .disabled(isImportingOnline || importLinkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .navigationTitle("导入在线歌单")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("关闭") { showImportOnline = false }
                    }
                }
            }
        }
        .alert("新建本地歌单", isPresented: $showCreateAlert) {
            TextField("歌单名称", text: $newPlaylistName)
            Button("取消", role: .cancel) { newPlaylistName = "" }
            Button("创建") {
                let name = newPlaylistName.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalName = name.isEmpty ? "新建歌单 \(playlists.count + 1)" : name
                newPlaylistName = ""
                Task {
                    let pl = Playlist(id: "pl_\(Int(Date().timeIntervalSince1970))", name: finalName, platform: "LOCAL", coverURL: "")
                    await LibraryDatabase.shared.upsertPlaylist(pl)
                    await reload()
                }
            }
        }
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folderURL):
                Task {
                    let found = await sources.scanLocalFolder(folderURL)
                    await reload()
                    audio.showToast("文件夹扫描完成：新增 \(found.count) 首")
                }
            case .failure(let error):
                audio.showToast("文件夹选择失败：\(error.localizedDescription)")
            }
        }
        .fileImporter(isPresented: $showAudioFilesPicker, allowedContentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                Task {
                    let found = await sources.importLocalFiles(urls)
                    await reload()
                    audio.showToast("单曲导入完成：新增 \(found.count) 首")
                }
            case .failure(let error):
                audio.showToast("音频选择失败：\(error.localizedDescription)")
            }
        }
    }

    private func performImportOnlinePlaylist() async {
        importError = nil
        guard let plID = CloudCatalogSearchService.parsePlaylistIDFromInput(importLinkText) else {
            importError = "未能识别有效歌单 ID，请输入网易云歌单链接或数字 ID"
            return
        }
        isImportingOnline = true
        defer { isImportingOnline = false }

        guard let detail = await CloudCatalogSearchService.fetchPlaylistDetail(wyPlaylistID: plID, limit: 150),
              !detail.tracks.isEmpty else {
            importError = "歌单拉取失败或歌单为空，请检查网络或 ID 是否公开"
            return
        }

        let localID = "imp_wy_\(plID)"
        let saved = Playlist(
            id: localID,
            name: detail.playlist.name,
            platform: "网易云导入",
            coverURL: detail.playlist.coverURL,
            isAccountSynced: true,
            trackCount: detail.tracks.count
        )
        await LibraryDatabase.shared.upsertPlaylist(saved)
        for t in detail.tracks {
            await LibraryDatabase.shared.addSong(t, to: localID)
        }
        await reload()
        showImportOnline = false
        audio.showToast("已导入《\(detail.playlist.name)》（\(detail.tracks.count) 首）")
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
            Text("我的").font(.system(size: 32, weight: .bold))
            Spacer()
            Menu {
                Button { showFolderPicker = true } label: {
                    Label("扫描本地文件夹", systemImage: "folder.badge.plus")
                }
                Button { showAudioFilesPicker = true } label: {
                    Label("选择本地音频文件 (多选)", systemImage: "music.note")
                }
            } label: {
                Image(systemName: "tray.and.arrow.down")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }

            Button {
                importError = nil
                showImportOnline = true
            } label: {
                Image(systemName: "link")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)

            Button {
                newPlaylistName = ""
                showCreateAlert = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .contentShape(Circle())
                    .nlLiquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
        }
    }

    private var recordWallBanner: some View {
        Button { showRecordWall = true } label: {
            HStack(spacing: 14) {
                if wallPreviewTracks.isEmpty {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.secondary.opacity(0.14))
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 24, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .frame(width: 72, height: 72)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 2), GridItem(.flexible(), spacing: 2)], spacing: 2) {
                        ForEach(wallPreviewTracks.prefix(4)) { t in
                            AlbumArtworkView(track: t, cornerRadius: 4)
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                    .frame(width: 72, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("我的唱片墙").font(.system(size: 16, weight: .bold)).foregroundStyle(.primary)
                    Text("聆听珍藏 · 错落拼贴 / 方格 / 海报壁纸").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous), interactive: true)
        }
        .buttonStyle(.plain)
    }

    private var coreQuickCards: some View {
        HStack(spacing: 10) {
            quickCard(title: "我的收藏", sub: "\(favCount) 首", icon: "heart.fill", color: .red) {
                Task {
                    coreListTracks = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.favoritesPlaylistID)
                    coreListTitle = "我的收藏"
                }
            }
            quickCard(title: "试听列表", sub: "\(audCount)/100 首", icon: "music.note", color: .indigo) {
                Task {
                    coreListTracks = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.auditionPlaylistID)
                    coreListTitle = "试听列表"
                }
            }
            quickCard(title: "本地与NAS", sub: "\(localCount) 首离线", icon: "folder.fill", color: .green) {
                Task {
                    coreListTracks = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.localPlaylistID)
                    coreListTitle = "本地与 NAS 音乐"
                }
            }
        }
    }

    private var downloadEntryBanner: some View {
        Button { showDownloadsSheet = true } label: {
            HStack(spacing: 12) {
                NLSFBadge(systemName: "arrow.down.circle.fill", color: .blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("离线下载与标签写入").font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary)
                    let doneCount = downloads.tasks.filter { $0.status == .completed }.count
                    Text("共 \(downloads.tasks.count) 个任务 · \(doneCount) 首可离线直接播放")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), interactive: true)
        }
        .buttonStyle(.plain)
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
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                if filtered.isEmpty {
                    Text(segment == 1 ? "暂无已导入的平台歌单，可点击右上角链接图标导入" : "暂无本地歌单")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(filtered) { pl in
                        Button { selectedPlaylist = pl } label: {
                            HStack(spacing: 12) {
                                AlbumArtworkView(track: coverTrack(for: pl), cornerRadius: 10).frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pl.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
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
            }
        }
    }

    private func reload() async {
        playlists = await LibraryDatabase.shared.fetchPlaylists()
        let favs = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.favoritesPlaylistID)
        let aud = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.auditionPlaylistID)
        let loc = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.localPlaylistID)
        favCount = favs.count
        audCount = aud.count
        localCount = loc.count
        if !favs.isEmpty {
            wallPreviewTracks = favs
        } else if !aud.isEmpty {
            wallPreviewTracks = aud
        }
    }
}
