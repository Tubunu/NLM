import SwiftUI
import UniformTypeIdentifiers

struct GlobalSearchSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss

    var onOpenSources: (() -> Void)? = nil

    @State private var searchScope = 0 // 0: 单曲, 1: 歌单
    @State private var query = ""
    @State private var selectedFilter = "ALL"
    @State private var results: [Track] = []
    @State private var playlistResults: [Playlist] = []
    @State private var selectedPlaylist: Playlist?
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    private let hotQueries = ["周杰伦", "陈奕迅", "林俊杰", "邓紫棋", "告五人", "米津玄师", "Taylor Swift"]

    private var filterChips: [(id: String, title: String)] {
        var chips: [(String, String)] = [("ALL", "聚合")]
        let channels = sources.activeExternalChannels.filter { ["wy", "kw", "kg", "mg", "tx"].contains($0) }
        for ch in (channels.isEmpty ? ["wy", "kw", "kg", "tx"] : channels) {
            chips.append((ch.uppercased(), ch.uppercased()))
        }
        chips.append(("LOCAL", "本地"))
        return chips
    }

    var body: some View {
        NavigationStack {
            List {
                if !sources.hasActiveExternalLXSource {
                    Section {
                        Button {
                            dismiss()
                            onOpenSources?()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "doc.badge.plus")
                                    .foregroundStyle(Color.accentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("导入 lx-userapi-v2 .json / .js 音源包")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("导入后即可免登录直连播放搜到的多平台云端曲目")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }

                Section {
                    Picker("搜索类型", selection: $searchScope) {
                        Text("单曲").tag(0)
                        Text("歌单").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: searchScope) { _, _ in
                        triggerDebouncedSearch(immediate: true)
                    }
                }

                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if prefs.saveSearchHistory && !prefs.searchHistory.isEmpty {
                        Section {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(prefs.searchHistory, id: \.self) { term in
                                        Button {
                                            query = term
                                            triggerDebouncedSearch(immediate: true)
                                        } label: {
                                            Text(term)
                                                .font(.system(size: 12.5, weight: .medium))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                                .foregroundStyle(Color.accentColor)
                                                .contentShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        } header: {
                            HStack {
                                Text("搜索历史")
                                Spacer()
                                Button("清空") { prefs.clearSearchHistory() }
                                    .font(.caption)
                            }
                        }
                    }

                    if prefs.showHotSearch {
                        Section("热门搜索") {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(hotQueries, id: \.self) { term in
                                        Button {
                                            query = term
                                            triggerDebouncedSearch(immediate: true)
                                        } label: {
                                            Text(term)
                                                .font(.system(size: 12.5, weight: .medium))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(Color.secondary.opacity(0.14), in: Capsule())
                                                .contentShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        }
                    }
                }

                if searchScope == 0 {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(filterChips, id: \.id) { chip in
                                    Button {
                                        selectedFilter = chip.id
                                        triggerDebouncedSearch(immediate: true)
                                    } label: {
                                        Text(chip.title)
                                            .font(.system(size: 12, weight: .semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(selectedFilter == chip.id ? Color.accentColor : Color.secondary.opacity(0.15), in: Capsule())
                                            .foregroundStyle(selectedFilter == chip.id ? .white : .primary)
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }
                }

                if isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(searchScope == 0 ? "正在检索多平台曲库..." : "正在检索云端歌单...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if searchScope == 0 {
                    if results.isEmpty && !isSearching {
                        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            ContentUnavailableView("输入关键词全网搜歌", systemImage: "magnifyingglass", description: Text("支持 WY / KW / KG / TX 聚合检索与本地 NAS"))
                        } else {
                            ContentUnavailableView("未找到匹配歌曲", systemImage: "magnifyingglass")
                        }
                    } else {
                        ForEach(results) { track in
                            Button {
                                prefs.addSearchHistory(query)
                                audio.playTrack(track, in: results)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    AlbumArtworkView(track: track, cornerRadius: 8).frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(track.title).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                        Text("\(track.artist) · \(track.album.isEmpty ? track.sourceLabel : track.album)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 3) {
                                        Text(track.platform.uppercased())
                                            .font(.system(size: 9.5, weight: .bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                                            .foregroundStyle(Color.accentColor)
                                        Text(track.quality.shortBadge)
                                            .font(.caption2.bold())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    if playlistResults.isEmpty && !isSearching {
                        ContentUnavailableView("输入关键词搜索公开歌单", systemImage: "music.note.list")
                    } else {
                        ForEach(playlistResults) { pl in
                            Button {
                                prefs.addSearchHistory(query)
                                selectedPlaylist = pl
                            } label: {
                                HStack(spacing: 12) {
                                    AlbumArtworkView(
                                        track: Track(
                                            id: pl.id, title: pl.name, artist: pl.platform, album: "",
                                            durationMs: 0, platform: pl.platform, sourceID: "", sourceLabel: "",
                                            quality: .lossless, streamURL: nil, coverURL: pl.coverURL.isEmpty ? nil : pl.coverURL,
                                            localBookmarkData: nil, paletteHex: ["#1E3A5F", "#4B3B6B", "#8ECAE6"], inlineLyrics: nil
                                        ),
                                        cornerRadius: 8
                                    )
                                    .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(pl.name).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                        Text("\(pl.platform) · \(pl.trackCount) 首").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: searchScope == 0 ? "全网搜索歌名、歌手（聚合 WY / KW / KG / TX）" : "搜索云端精选歌单")
            .onChange(of: query) { _, _ in
                triggerDebouncedSearch()
            }
            .onSubmit(of: .search) {
                prefs.addSearchHistory(query)
                triggerDebouncedSearch(immediate: true)
            }
            .sheet(item: $selectedPlaylist) { pl in
                PlaylistDetailSheetView(playlist: pl)
            }
            .navigationTitle("搜索")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("取消") { dismiss() } } }
        }
    }

    private func triggerDebouncedSearch(immediate: Bool = false) {
        searchTask?.cancel()
        let q = query
        let filter = selectedFilter
        let scope = searchScope
        searchTask = Task {
            if !immediate && !q.isEmpty {
                try? await Task.sleep(for: .milliseconds(320))
                if Task.isCancelled { return }
            }
            isSearching = true
            if scope == 0 {
                var list = await sources.searchAll(query: q, platformFilter: filter)
                if prefs.deduplicateSearchResults {
                    var seen: Set<String> = []
                    list = list.filter { t in
                        let key = CloudCatalogSearchService.normalizeTitleArtistKey(title: t.title, artist: t.artist)
                        if seen.contains(key) { return false }
                        seen.insert(key)
                        return true
                    }
                }
                if !Task.isCancelled {
                    results = list
                }
            } else {
                let pls = await CloudCatalogSearchService.searchPlaylists(query: q, limit: 20)
                if !Task.isCancelled {
                    playlistResults = pls
                }
            }
            if !Task.isCancelled {
                isSearching = false
            }
        }
    }
}

struct ShazamRecognitionSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(\.dismiss) private var dismiss
    @State private var recognizer = ShazamRecognizer()
    @State private var showAudioFilePicker = false
    @State private var isSearchingMatched = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Spacer()
                Button {
                    recognizer.startRecognition()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.blue.opacity(recognizer.isListening ? 0.35 : 0.20))
                            .frame(width: 140, height: 140)
                        Image(systemName: "waveform.badge.magnifyingglass")
                            .font(.system(size: 46))
                            .foregroundStyle(.blue)
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)

                Text(recognizer.statusText)
                    .font(.headline)
                    .multilineTextAlignment(.center)

                Button {
                    showAudioFilePicker = true
                } label: {
                    Label("导入本地音频片段识曲", systemImage: "doc.badge.waveform")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)

                if let title = recognizer.matchedTitle {
                    VStack(spacing: 10) {
                        Text(title).font(.title3.bold())
                        Text(recognizer.matchedArtist ?? "").font(.subheadline).foregroundStyle(.secondary)
                        Button {
                            isSearchingMatched = true
                            Task {
                                let q = "\(title) \(recognizer.matchedArtist ?? "")"
                                let hits = await sources.searchAll(query: q, platformFilter: "ALL")
                                isSearchingMatched = false
                                if let first = hits.first {
                                    audio.playTrack(first, in: hits)
                                    dismiss()
                                } else {
                                    audio.showToast("暂未搜到《\(title)》")
                                }
                            }
                        } label: {
                            HStack {
                                if isSearchingMatched { ProgressView().controlSize(.mini) }
                                Text("搜索并直接播放")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                Spacer()
            }
            .padding()
            .navigationTitle("听歌识曲 (ShazamKit)")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { recognizer.stopRecognition(); dismiss() } } }
            .sheet(isPresented: $showAudioFilePicker) {
                NLDocumentFilePicker(contentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .aiff]) { urls in
                    showAudioFilePicker = false
                    if let url = urls.first {
                        Task { await recognizer.recognizeAudioFile(url: url) }
                    }
                } onCancel: {
                    showAudioFilePicker = false
                }
                .ignoresSafeArea()
            }
        }
    }
}

struct PlaylistDetailSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    let playlist: Playlist
    @State private var songs: [Track] = []
    @State private var displayTitle: String = ""
    @State private var isLoading = false
    @State private var isSavedToLocal = false
    @State private var showRenameAlert = false
    @State private var renameInput = ""
    @State private var selectedAlbumTrack: Track?

    private var isCloudPlaylist: Bool {
        playlist.id.hasPrefix("cloud_wy_")
    }

    private var isProtectedBuiltin: Bool {
        [LibraryDatabase.favoritesPlaylistID, LibraryDatabase.auditionPlaylistID, LibraryDatabase.localPlaylistID].contains(playlist.id)
    }

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在加载歌单曲目...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button("播放全部 (\(songs.count) 首)") {
                        if let first = songs.first {
                            audio.playTrack(first, in: songs)
                            dismiss()
                        }
                    }
                    .disabled(songs.isEmpty)

                    if isCloudPlaylist && !songs.isEmpty {
                        Button(isSavedToLocal ? "已收藏到本地歌单" : "收藏此歌单到本地") {
                            Task {
                                let localID = "saved_\(playlist.id)"
                                let saved = Playlist(id: localID, name: playlist.name, platform: "云端收藏", coverURL: playlist.coverURL, isAccountSynced: true, trackCount: songs.count)
                                await LibraryDatabase.shared.upsertPlaylist(saved)
                                for t in songs {
                                    await LibraryDatabase.shared.addSong(t, to: localID)
                                }
                                isSavedToLocal = true
                                audio.showToast("已收藏歌单《\(playlist.name)》")
                            }
                        }
                        .disabled(isSavedToLocal)
                    }
                }

                if songs.isEmpty && !isLoading {
                    ContentUnavailableView("歌单暂无歌曲", systemImage: "music.note.list")
                } else {
                    ForEach(songs) { track in
                        HStack(spacing: 12) {
                            Button {
                                audio.playTrack(track, in: songs)
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    AlbumArtworkView(track: track, cornerRadius: 8).frame(width: 44, height: 44)
                                    VStack(alignment: .leading) {
                                        Text(track.title).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                        Text("\(track.artist) · \(track.album.isEmpty ? track.sourceLabel : track.album)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if let albId = track.extraMeta["albumId"], !albId.isEmpty, albId.allSatisfy(\.isNumber) {
                                Button {
                                    selectedAlbumTrack = track
                                } label: {
                                    Image(systemName: "opticaldisc")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 28, height: 28)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .onDelete { offsets in
                        guard !isCloudPlaylist else { return }
                        for idx in offsets {
                            let target = songs[idx]
                            Task { await LibraryDatabase.shared.removeSong(songKey: target.songKey, from: playlist.id) }
                        }
                        songs.remove(atOffsets: offsets)
                    }
                }
            }
            .navigationTitle(displayTitle.isEmpty ? playlist.name : displayTitle)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if !isCloudPlaylist && !isProtectedBuiltin {
                            Button {
                                renameInput = displayTitle.isEmpty ? playlist.name : displayTitle
                                showRenameAlert = true
                            } label: {
                                Label("重命名歌单", systemImage: "pencil")
                            }
                        }
                        if !isCloudPlaylist {
                            Button {
                                Task {
                                    let removed = await LibraryDatabase.shared.deduplicatePlaylist(playlistID: playlist.id)
                                    songs = await LibraryDatabase.shared.fetchSongs(playlistID: playlist.id)
                                    audio.showToast("已去重 \(removed) 首重复歌曲")
                                }
                            } label: {
                                Label("跨平台同曲去重", systemImage: "sparkles")
                            }
                        }
                        Button {
                            DownloadManager.shared.enqueueBatch(tracks: Array(songs.prefix(30)), expectedQuality: audio.expectedNetworkQuality)
                            audio.showToast("已加入批量离线下载队列")
                        } label: {
                            Label("批量下载本歌单", systemImage: "arrow.down.circle")
                        }
                        if !isCloudPlaylist && !isProtectedBuiltin {
                            Divider()
                            Button(role: .destructive) {
                                Task {
                                    await LibraryDatabase.shared.deletePlaylist(id: playlist.id)
                                    dismiss()
                                }
                            } label: {
                                Label("删除歌单", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } }
            }
            .alert("重命名歌单", isPresented: $showRenameAlert) {
                TextField("新歌单名称", text: $renameInput)
                Button("取消", role: .cancel) {}
                Button("保存") {
                    let clean = renameInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty else { return }
                    displayTitle = clean
                    Task { await LibraryDatabase.shared.renamePlaylist(id: playlist.id, newName: clean) }
                }
            }
            .sheet(item: $selectedAlbumTrack) { t in
                AlbumDetailSheetView(
                    albumID: t.extraMeta["albumId"] ?? "",
                    albumName: t.album,
                    artistName: t.artist
                )
            }
            .task {
                displayTitle = playlist.name
                isLoading = true
                if isCloudPlaylist {
                    if let detail = await CloudCatalogSearchService.fetchPlaylistDetail(wyPlaylistID: playlist.id, limit: 100) {
                        songs = detail.tracks
                    }
                } else {
                    songs = await LibraryDatabase.shared.fetchSongs(playlistID: playlist.id)
                }
                isLoading = false
            }
        }
    }
}

struct AlbumDetailSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    let albumID: String
    let albumName: String
    let artistName: String

    @State private var detail: AlbumDetail?
    @State private var isLoading = true
    @State private var saved = false

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在加载专辑详情...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if let detail {
                    Section {
                        HStack(spacing: 14) {
                            AlbumArtworkView(
                                track: Track(
                                    id: detail.id, title: detail.name, artist: detail.artist, album: detail.name,
                                    durationMs: 0, platform: "wy", sourceID: "", sourceLabel: "",
                                    quality: .lossless, streamURL: nil, coverURL: detail.coverURL.isEmpty ? nil : detail.coverURL,
                                    localBookmarkData: nil, paletteHex: ["#26283B", "#403B68", "#8ECAE6"], inlineLyrics: nil
                                ),
                                cornerRadius: 12
                            )
                            .frame(width: 72, height: 72)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(detail.name).font(.headline)
                                Text(detail.artist).font(.subheadline).foregroundStyle(.secondary)
                                if !detail.publishDate.isEmpty {
                                    Text("发行：\(detail.publishDate)").font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                        }
                        if !detail.description.isEmpty {
                            Text(detail.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                        }
                        Button(saved ? "已收藏整张专辑到歌单" : "整张专辑收藏为本地歌单") {
                            Task {
                                let pid = "alb_\(detail.id)"
                                let pl = Playlist(id: pid, name: detail.name, platform: "专辑收藏", coverURL: detail.coverURL, isAccountSynced: true, trackCount: detail.tracks.count)
                                await LibraryDatabase.shared.upsertPlaylist(pl)
                                for t in detail.tracks {
                                    await LibraryDatabase.shared.addSong(t, to: pid)
                                }
                                saved = true
                                audio.showToast("已收藏专辑《\(detail.name)》")
                            }
                        }
                        .disabled(saved)
                    }

                    Section("专辑曲目 (\(detail.tracks.count))") {
                        ForEach(detail.tracks) { track in
                            Button {
                                audio.playTrack(track, in: detail.tracks)
                                dismiss()
                            } label: {
                                HStack {
                                    Text(track.title).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                    Spacer()
                                    Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                } else {
                    ContentUnavailableView("暂无公开专辑曲目信息", systemImage: "opticaldisc")
                }
            }
            .navigationTitle(albumName.isEmpty ? "专辑详情" : albumName)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
            .task {
                isLoading = true
                detail = await CloudCatalogSearchService.fetchAlbumDetail(albumID: albumID)
                isLoading = false
            }
        }
    }
}

struct TrackListSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss
    let title: String
    let tracks: [Track]

    var body: some View {
        NavigationStack {
            List {
                if tracks.isEmpty {
                    ContentUnavailableView("暂无曲目", systemImage: "music.note")
                } else {
                    ForEach(tracks) { track in
                        Button {
                            audio.playTrack(track, in: tracks)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                AlbumArtworkView(track: track, cornerRadius: 8).frame(width: 44, height: 44)
                                VStack(alignment: .leading) {
                                    Text(track.title).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                    Text("\(track.artist) · \(track.sourceLabel)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
    }
}

struct ArtistTracksSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(\.dismiss) private var dismiss

    let artistName: String
    @State private var tracks: [Track] = []
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在检索 \(artistName) 的作品...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if tracks.isEmpty {
                    ContentUnavailableView("未找到该歌手作品", systemImage: "person.wave.2")
                } else {
                    ForEach(tracks) { track in
                        Button {
                            audio.playTrack(track, in: tracks)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                AlbumArtworkView(track: track, cornerRadius: 8).frame(width: 44, height: 44)
                                VStack(alignment: .leading) {
                                    Text(track.title).font(.subheadline.bold()).foregroundStyle(.primary).lineLimit(1)
                                    Text("\(track.artist) · \(track.album)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Text(track.platform.uppercased())
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle(artistName)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
            .task {
                isLoading = true
                tracks = await sources.searchAll(query: artistName, platformFilter: "ALL")
                isLoading = false
            }
        }
    }
}

struct AddToPlaylistSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    let track: Track
    @State private var playlists: [Playlist] = []
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("新建并加入") {
                    HStack {
                        TextField("输入新歌单名称", text: $newName)
                        Button("创建") {
                            let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            Task {
                                let pl = Playlist(id: "pl_\(Int(Date().timeIntervalSince1970))", name: clean, platform: "LOCAL", coverURL: track.coverURL ?? "")
                                await LibraryDatabase.shared.upsertPlaylist(pl)
                                await LibraryDatabase.shared.addSong(track, to: pl.id)
                                audio.showToast("已加入《\(clean)》")
                                dismiss()
                            }
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("选择已有歌单") {
                    ForEach(playlists) { pl in
                        Button {
                            Task {
                                await LibraryDatabase.shared.addSong(track, to: pl.id)
                                audio.showToast("已加入《\(pl.name)》")
                                dismiss()
                            }
                        } label: {
                            HStack {
                                Text(pl.name).foregroundStyle(.primary)
                                Spacer()
                                Text("\(pl.trackCount) 首").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("收藏到歌单")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("取消") { dismiss() } } }
            .task {
                playlists = await LibraryDatabase.shared.fetchPlaylists()
            }
        }
    }
}

struct QueueSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(audio.queue.enumerated()), id: \.element.id) { idx, track in
                Button {
                    audio.playTrack(track)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Text("\(idx + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        AlbumArtworkView(track: track, cornerRadius: 8).frame(width: 40, height: 40)
                        VStack(alignment: .leading) {
                            Text(track.title).font(.subheadline.bold()).foregroundStyle(idx == audio.currentIndex ? Color.accentColor : .primary).lineLimit(1)
                            Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            .navigationTitle("播放队列 (\(audio.queue.count))")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
    }
}

struct QualityPickerSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(AudioQuality.allCases) { q in
                Button {
                    audio.switchQuality(q)
                    dismiss()
                } label: {
                    HStack {
                        Text(q.displayName).foregroundStyle(.primary)
                        Spacer()
                        if audio.activeQuality == q {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .navigationTitle("切换音质并重新解析")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
    }
}

struct SleepTimerSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach([0, 15, 30, 60], id: \.self) { min in
                    Button(min == 0 ? "关闭睡眠定时" : "\(min) 分钟后停止播放") {
                        audio.setSleepTimer(minutes: min == 0 ? nil : min)
                        dismiss()
                    }
                }
            }
            .navigationTitle("睡眠定时")
        }
    }
}

struct CommentsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let track: Track

    @State private var comments: [SongComment] = []
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在加载云端热门评论...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else if comments.isEmpty {
                    ContentUnavailableView("暂无云端热门评论", systemImage: "bubble.left")
                } else {
                    ForEach(comments) { c in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(c.author).font(.caption.bold()).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(c.likes) 赞").font(.caption).foregroundStyle(.secondary)
                            }
                            Text(c.content).font(.subheadline)
                            if !c.timeLabel.isEmpty {
                                Text(c.timeLabel).font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("\(track.title) · 评论")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
            .task {
                isLoading = true
                if let wyID = await CloudCatalogSearchService.resolveWYSongID(for: track) {
                    comments = await CloudCatalogSearchService.fetchWYComments(songID: wyID, limit: 30)
                }
                isLoading = false
            }
        }
    }
}

struct BackupRestoreSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []
    @State private var statusMessage: String?
    @State private var hasPending = false
    @State private var showImportJSON = false

    var body: some View {
        NavigationStack {
            List {
                if hasPending {
                    Section("检测到未完成的恢复检查点") {
                        Button("回退到恢复前数据快照") {
                            Task {
                                do {
                                    try await BackupCoordinator.shared.rollbackToCheckpoint()
                                    hasPending = false
                                    statusMessage = "已回滚到恢复前检查点"
                                } catch {
                                    statusMessage = error.localizedDescription
                                }
                            }
                        }
                        Button("放弃检查点", role: .destructive) {
                            Task {
                                await BackupCoordinator.shared.abandonPendingJournal()
                                hasPending = false
                            }
                        }
                    }
                }

                Section("版本化 JSON v3 备份（兼容 Android v3.4）") {
                    Button("立即创建备份快照") {
                        Task {
                            do {
                                let url = try await BackupCoordinator.shared.createBackupFile()
                                files = await BackupCoordinator.shared.listBackupFiles()
                                statusMessage = "已创建：\(url.lastPathComponent)"
                            } catch {
                                statusMessage = error.localizedDescription
                            }
                        }
                    }
                    Button("导入外部 NLmusic JSON 备份文件") {
                        showImportJSON = true
                    }
                    if let statusMessage {
                        Text(statusMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("历史备份版本") {
                    if files.isEmpty {
                        Text("暂无本地备份文件").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(files, id: \.self) { file in
                            HStack {
                                Text(file.lastPathComponent).font(.caption).lineLimit(1)
                                Spacer()
                                ShareLink(item: file) {
                                    Image(systemName: "square.and.arrow.up")
                                }
                                .buttonStyle(.borderless)
                                Button("恢复") {
                                    Task {
                                        do {
                                            try await BackupCoordinator.shared.restore(from: file)
                                            statusMessage = "已原子恢复：\(file.lastPathComponent)"
                                        } catch {
                                            statusMessage = error.localizedDescription
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            .navigationTitle("备份管理")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .sheet(isPresented: $showImportJSON) {
                NLDocumentFilePicker(contentTypes: [.json, .plainText, .data]) { urls in
                    showImportJSON = false
                    guard let url = urls.first else { return }
                    let accessed = url.startAccessingSecurityScopedResource()
                    Task {
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        do {
                            try await BackupCoordinator.shared.restore(from: url)
                            statusMessage = "已从外部文件原子恢复：\(url.lastPathComponent)"
                        } catch {
                            statusMessage = "备份导入失败：\(error.localizedDescription)"
                        }
                    }
                } onCancel: {
                    showImportJSON = false
                }
                .ignoresSafeArea()
            }
            .task {
                files = await BackupCoordinator.shared.listBackupFiles()
                hasPending = await BackupCoordinator.shared.hasPendingRestoreJournal()
            }
        }
    }
}

struct StorageCleanupSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var breakdown: (audioCache: Int64, artworkCache: Int64, backups: Int64) = (0, 0, 0)

    var body: some View {
        NavigationStack {
            Form {
                Section("存储明细") {
                    LabeledContent("离线下载目录", value: ByteCountFormatter.string(fromByteCount: breakdown.audioCache, countStyle: .file))
                    LabeledContent("图片与临时缓存", value: ByteCountFormatter.string(fromByteCount: breakdown.artworkCache, countStyle: .file))
                    LabeledContent("版本化 JSON 备份", value: ByteCountFormatter.string(fromByteCount: breakdown.backups, countStyle: .file))
                }
                Button("清理临时缓存", role: .destructive) {
                    Task {
                        await BackupCoordinator.shared.clearTemporaryCaches()
                        breakdown = await BackupCoordinator.shared.storageBreakdownBytes()
                    }
                }
            }
            .navigationTitle("存储空间管理")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .task { breakdown = await BackupCoordinator.shared.storageBreakdownBytes() }
        }
    }
}

struct DownloadTasksSheetView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(DownloadManager.self) private var downloads
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                Section("下载后写入规则") {
                    TextField("文件命名模板", text: $bPrefs.downloadNamingTemplate)
                    Toggle("下载后写入专辑图片", isOn: $bPrefs.embedArtworkOnDownload)
                    Toggle("下载后写入独立/内嵌歌词", isOn: $bPrefs.embedLyricsOnDownload)
                }
                Section("下载任务 (\(downloads.tasks.count))") {
                    if downloads.tasks.isEmpty {
                        Text("暂无下载任务").foregroundStyle(.secondary)
                    } else {
                        ForEach(downloads.tasks) { t in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(t.title) - \(t.artist)").font(.subheadline.bold()).lineLimit(1)
                                        Text("\(t.status.rawValue) · \(t.requestedQuality.shortBadge)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if t.status == .downloading {
                                        Button("取消") { downloads.cancelTask(id: t.id) }
                                            .font(.caption.bold())
                                    } else if t.status == .failed {
                                        Button("重试") { downloads.retryTask(id: t.id) }
                                            .font(.caption.bold())
                                    } else if t.status == .completed, let snap = t.trackSnapshot {
                                        Button("播放") {
                                            audio.playTrack(snap)
                                            dismiss()
                                        }
                                        .font(.caption.bold())
                                    }
                                }
                                if t.status == .downloading || t.status == .tagging {
                                    ProgressView(value: t.progress)
                                }
                                if let err = t.errorMessage, t.status == .failed {
                                    Text(err).font(.caption2).foregroundStyle(.red)
                                }
                            }
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                downloads.deleteDownloadedTask(id: downloads.tasks[idx].id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("下载管理与设置")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

struct RuntimeLogSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var logText = RuntimeLog.shared.snapshotText()

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(logText)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("全局运行日志")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("清空") {
                        RuntimeLog.shared.clear()
                        logText = RuntimeLog.shared.snapshotText()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: logText) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
    }
}
