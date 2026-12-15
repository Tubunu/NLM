import SwiftUI

struct GlobalSearchSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(\.dismiss) private var dismiss

    var onOpenSources: (() -> Void)? = nil

    @State private var query = ""
    @State private var selectedFilter = "ALL"
    @State private var results: [Track] = DemoSeedTracks.all
    @State private var isSearching = false
    @State private var searchTask: Task<Void, Never>?

    private var filterChips: [(id: String, title: String)] {
        var chips: [(String, String)] = [("ALL", "聚合")]
        for ch in sources.activeExternalChannels where ["wy", "kw", "kg", "mg", "tx"].contains(ch) {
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
                                    Text("导入后即可免登录搜索与播放多平台云端曲库")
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
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(filterChips, id: \.id) { chip in
                                Button {
                                    selectedFilter = chip.id
                                    triggerDebouncedSearch()
                                } label: {
                                    Text(chip.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(selectedFilter == chip.id ? Color.accentColor : Color.secondary.opacity(0.15), in: Capsule())
                                        .foregroundStyle(selectedFilter == chip.id ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                }

                if isSearching {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在检索多平台曲库...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if results.isEmpty && !isSearching {
                    ContentUnavailableView("未找到匹配歌曲", systemImage: "magnifyingglass")
                } else {
                    ForEach(results) { track in
                        Button {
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
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: sources.hasActiveExternalLXSource ? "全网搜索歌名、歌手（免登录解析）" : "搜索本地与 NAS 音乐、歌手")
            .onChange(of: query) { _, _ in
                triggerDebouncedSearch()
            }
            .onSubmit(of: .search) {
                triggerDebouncedSearch(immediate: true)
            }
            .navigationTitle("搜索")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("取消") { dismiss() } } }
        }
    }

    private func triggerDebouncedSearch(immediate: Bool = false) {
        searchTask?.cancel()
        let q = query
        let filter = selectedFilter
        searchTask = Task {
            if !immediate && !q.isEmpty {
                try? await Task.sleep(for: .milliseconds(320))
                if Task.isCancelled { return }
            }
            isSearching = true
            let list = await sources.searchAll(query: q, platformFilter: filter)
            if !Task.isCancelled {
                results = list
                isSearching = false
            }
        }
    }
}

struct ShazamRecognitionSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var recognizer = ShazamRecognizer()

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
                }
                .buttonStyle(.plain)

                Text(recognizer.statusText).font(.headline)

                if let title = recognizer.matchedTitle {
                    VStack(spacing: 4) {
                        Text(title).font(.title3.bold())
                        Text(recognizer.matchedArtist ?? "").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding()
                    .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                Spacer()
            }
            .padding()
            .navigationTitle("听歌识曲 (ShazamKit)")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { recognizer.stopRecognition(); dismiss() } } }
        }
    }
}

struct PlaylistDetailSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    let playlist: Playlist
    @State private var songs: [Track] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("播放全部 (\(songs.count) 首)") {
                        if let first = songs.first {
                            audio.playTrack(first, in: songs)
                            dismiss()
                        }
                    }
                    .disabled(songs.isEmpty)
                }
                ForEach(songs) { track in
                    Button {
                        audio.playTrack(track, in: songs)
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            AlbumArtworkView(track: track, cornerRadius: 8).frame(width: 44, height: 44)
                            VStack(alignment: .leading) {
                                Text(track.title).font(.subheadline.bold()).foregroundStyle(.primary)
                                Text(track.artist).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle(playlist.name)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
            .task {
                let loaded = await LibraryDatabase.shared.fetchSongs(playlistID: playlist.id)
                songs = loaded.isEmpty ? DemoSeedTracks.all : loaded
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
            List(tracks) { track in
                Button {
                    audio.playTrack(track, in: tracks)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        AlbumArtworkView(track: track, cornerRadius: 8).frame(width: 44, height: 44)
                        VStack(alignment: .leading) {
                            Text(track.title).font(.subheadline.bold()).foregroundStyle(.primary)
                            Text(track.artist).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(title)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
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
                            Text(track.title).font(.subheadline.bold()).foregroundStyle(idx == audio.currentIndex ? Color.accentColor : .primary)
                            Text(track.artist).font(.caption).foregroundStyle(.secondary)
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
                    audio.activeQuality = q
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
            .navigationTitle("期望音质")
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

    private let comments = [
        SongComment(id: "1", author: "凌晨三点的耳机", content: "AMLL 逐字长音强调搭配 iOS 27 液态玻璃非常通透耐看。", likes: 842, timeLabel: "2 小时前"),
        SongComment(id: "2", author: "HiFi 声学笔记", content: "十段均衡器切纯净人声再加 20% 空间混响，人声结像清晰。", likes: 319, timeLabel: "昨天")
    ]

    var body: some View {
        NavigationStack {
            List(comments) { c in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(c.author).font(.caption.bold()).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(c.likes) 赞").font(.caption).foregroundStyle(.secondary)
                    }
                    Text(c.content).font(.subheadline)
                }
            }
            .navigationTitle("\(track.title) · 评论")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
    }
}

struct BackupRestoreSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var files: [URL] = []
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            List {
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
                    if let statusMessage {
                        Text(statusMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("历史备份版本") {
                    ForEach(files, id: \.self) { file in
                        HStack {
                            Text(file.lastPathComponent).font(.caption).lineLimit(1)
                            Spacer()
                            Button("恢复") {
                                Task {
                                    try? await BackupCoordinator.shared.restore(from: file)
                                    statusMessage = "已原子恢复：\(file.lastPathComponent)"
                                }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .navigationTitle("备份管理")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .task { files = await BackupCoordinator.shared.listBackupFiles() }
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
                            VStack(alignment: .leading) {
                                Text("\(t.title) - \(t.artist)").font(.subheadline.bold())
                                Text("\(t.status.rawValue) · \(t.requestedQuality.shortBadge)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("下载设置")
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
