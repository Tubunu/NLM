import Photos
import SwiftUI
import UIKit

struct ListeningStatsSheetView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(\.dismiss) private var dismiss

    enum StatPeriod: String, CaseIterable, Identifiable {
        case today = "今日"
        case week = "近7天"
        case month = "近30天"
        case all = "累计"
        var id: String { rawValue }
        var days: Int? {
            switch self {
            case .today: return 1
            case .week: return 7
            case .month: return 30
            case .all: return nil
            }
        }
    }

    @State private var period: StatPeriod = .all
    @State private var totals: (millis: Int64, plays: Int, uniqueSongs: Int) = (0, 0, 0)
    @State private var streakDays: Int = 0
    @State private var dayBuckets: [ListeningDayBucket] = []
    @State private var hourly: [HourlyBucket] = []
    @State private var topSongs: [TopSongStat] = []
    @State private var selectedDay: String?
    @State private var selectedDaySongs: [TopSongStat] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("统计周期", selection: $period) {
                        ForEach(StatPeriod.allCases) { p in Text(p.rawValue).tag(p) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: period) { _, _ in
                        Task { await loadPeriodStats() }
                    }

                    HStack(spacing: 10) {
                        statCard(value: String(format: "%.1f h", Double(totals.millis) / 3_600_000.0), label: "累计时长")
                        statCard(value: "\(totals.plays)", label: "播放次数")
                        statCard(value: "\(totals.uniqueSongs)", label: "不同歌曲")
                        statCard(value: "\(streakDays) 天", label: "连续听歌")
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("听歌日历 · 最近 16 周").font(.headline)
                            Spacer()
                            Text("点击有记录日期查看明细").font(.caption2).foregroundStyle(.secondary)
                        }
                        let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 16)
                        LazyVGrid(columns: cols, spacing: 4) {
                            ForEach(0..<112, id: \.self) { idx in
                                let bucket = idx < dayBuckets.count ? dayBuckets[idx] : nil
                                let lvl = bucket.map { min(4, Int($0.totalMillis / 600_000) + 1) } ?? 0
                                Button {
                                    if let bucket {
                                        selectedDay = bucket.day
                                        Task { selectedDaySongs = await LibraryDatabase.shared.fetchDayDetails(day: bucket.day) }
                                    }
                                } label: {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(lvl == 0 ? Color.secondary.opacity(0.16) : Color.accentColor.opacity(0.25 * Double(lvl)))
                                        .aspectRatio(1, contentMode: .fit)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if let selectedDay {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(selectedDay) 听歌记录（\(selectedDaySongs.count) 首）")
                                    .font(.caption.bold())
                                    .foregroundStyle(.secondary)
                                ForEach(selectedDaySongs.prefix(5)) { row in
                                    let mins = max(1, Int(row.totalMillis / 60_000))
                                    HStack {
                                        Text(row.title).font(.caption).lineLimit(1)
                                        Spacer()
                                        Text("\(row.totalPlays) 次 · \(mins) 分钟")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.top, 6)
                        }
                    }
                    .padding(14)
                    .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("听歌时间分布（0–23 时）").font(.headline)
                        let maxMs = max(1, hourly.map(\.totalMillis).max() ?? 1)
                        HStack(alignment: .bottom, spacing: 3) {
                            ForEach(hourly) { bucket in
                                let ratio = Double(bucket.totalMillis) / Double(maxMs)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(Color.accentColor.opacity(0.8))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: max(4, ratio * 64))
                            }
                        }
                        .frame(height: 68)
                    }
                    .padding(14)
                    .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("最常听歌曲排行 (\(period.rawValue))").font(.headline)
                        if topSongs.isEmpty {
                            Text("暂无播放统计记录，播放歌曲后会自动累积。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(topSongs.enumerated()), id: \.element.id) { idx, row in
                                Button {
                                    Task {
                                        let hits = await sources.searchAll(query: "\(row.title) \(row.artist)", platformFilter: "ALL")
                                        if let first = hits.first {
                                            audio.playTrack(first, in: hits)
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    let mins = max(1, Int(row.totalMillis / 60_000))
                                    HStack(spacing: 10) {
                                        Text("\(idx + 1)")
                                            .font(.caption.bold().monospacedDigit())
                                            .foregroundStyle(idx < 3 ? Color.accentColor : .secondary)
                                            .frame(width: 22)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(row.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                            Text("\(row.artist) · \(row.platform)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                        Text("\(row.totalPlays) 次 · \(mins)m")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .padding()
            }
            .navigationTitle("听歌统计")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .task {
                await loadPeriodStats()
                dayBuckets = await LibraryDatabase.shared.fetch16WeekHeatmap()
                hourly = await LibraryDatabase.shared.fetchHourlyDistribution()
                streakDays = await LibraryDatabase.shared.fetchListeningStreakDays()
            }
        }
    }

    private func loadPeriodStats() async {
        totals = await LibraryDatabase.shared.fetchTotals(days: period.days)
        topSongs = await LibraryDatabase.shared.fetchTopSongs(days: period.days, limit: 20)
    }

    private func statCard(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.headline.bold())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct RecordWallSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var layout: RecordWallLayout = .collage
    @State private var columnsCount = 3
    @State private var exportStatus: String?
    @State private var wallTracks: [Track] = []
    @State private var loadedCovers: [String: UIImage] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("版式", selection: $layout) {
                        ForEach(RecordWallLayout.allCases) { l in Text(l.rawValue).tag(l) }
                    }
                    .pickerStyle(.segmented)

                    if layout == .grid {
                        Stepper("展示列数：\(columnsCount) 列", value: $columnsCount, in: 3...4)
                    }

                    if wallTracks.isEmpty {
                        ContentUnavailableView(
                            "暂无可展示唱片",
                            systemImage: "opticaldisc",
                            description: Text("播放或收藏几首歌曲后，即可生成错落拼贴 / 方格 / 海报壁纸。")
                        )
                        .padding(.vertical, 40)
                    } else {
                        wallPosterView(asWallpaper: false)
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }

                    HStack(spacing: 10) {
                        Button("保存海报到相册") { exportToPhotos(asWallpaper: false) }
                            .buttonStyle(.borderedProminent)
                            .frame(maxWidth: .infinity)
                            .disabled(wallTracks.isEmpty)
                        Button("生成手机壁纸 (9:19.5)") { exportToPhotos(asWallpaper: true) }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity)
                            .disabled(wallTracks.isEmpty)
                    }

                    if let exportStatus {
                        Text(exportStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("我的唱片墙")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } }
            }
            .task {
                let favs = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.favoritesPlaylistID)
                let aud = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.auditionPlaylistID)
                let loc = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.localPlaylistID)
                let merged = favs + aud + loc
                if !merged.isEmpty {
                    wallTracks = merged
                } else {
                    wallTracks = AudioPlaybackCoordinator.shared.queue
                }
                await preloadCovers()
            }
        }
    }

    private func preloadCovers() async {
        for track in wallTracks.prefix(8) {
            guard let raw = track.coverURL, let url = URL(string: raw), loadedCovers[track.songKey] == nil else { continue }
            if let (data, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: data) {
                loadedCovers[track.songKey] = img
            }
        }
    }

    @ViewBuilder
    private func coverTile(track: Track, size: CGFloat, corner: CGFloat) -> some View {
        if let uiImg = loadedCovers[track.songKey] {
            Image(uiImage: uiImg)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        } else {
            EditorialCoverPlaceholder(track: track)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
    }

    private func wallPosterView(asWallpaper: Bool) -> some View {
        let items = wallTracks.count >= 8 ? Array(wallTracks.prefix(8)) : Array((wallTracks + wallTracks).prefix(8))
        return VStack(alignment: .leading, spacing: 14) {
            if asWallpaper { Spacer(minLength: 40) }
            VStack(alignment: .leading, spacing: 2) {
                Text("NLmusic · 我的唱片墙").font(.headline).foregroundStyle(.white)
                Text("聆听珍藏 · \(layout.rawValue)").font(.caption).foregroundStyle(.white.opacity(0.65))
            }

            switch layout {
            case .collage:
                ZStack {
                    ForEach(Array(items.prefix(6).enumerated()), id: \.offset) { idx, track in
                        let angle = Double([-9, 7, -4, 11, -6, 5][idx % 6])
                        let ox = CGFloat([-68, 62, -45, 72, -18, 40][idx % 6])
                        let oy = CGFloat([-85, -75, 5, 18, 92, 102][idx % 6])
                        coverTile(track: track, size: 122, corner: 16)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 1))
                            .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
                            .rotationEffect(.degrees(angle))
                            .offset(x: ox, y: oy)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 330)

            case .grid:
                let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: columnsCount)
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(Array(items.prefix(columnsCount == 3 ? 6 : 8).enumerated()), id: \.offset) { _, track in
                        coverTile(track: track, size: columnsCount == 3 ? 98 : 72, corner: 10)
                    }
                }

            case .poster:
                VStack(alignment: .leading, spacing: 12) {
                    if let hero = items.first {
                        HStack(spacing: 14) {
                            coverTile(track: hero, size: 132, corner: 16)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("FEATURED VINYL").font(.system(size: 9, weight: .bold)).tracking(1.4).foregroundStyle(.white.opacity(0.5))
                                Text(hero.title).font(.title3.bold()).foregroundStyle(.white).lineLimit(2)
                                Text(hero.artist).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                            }
                        }
                    }
                    Divider().background(.white.opacity(0.2))
                    ForEach(Array(items.prefix(5).enumerated()), id: \.offset) { idx, t in
                        HStack {
                            Text(String(format: "%02d", idx + 1)).font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.45))
                            Text(t.title).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            Spacer()
                            Text(t.artist).font(.caption2).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                        }
                    }
                }
            }

            if asWallpaper { Spacer(minLength: 40) }
        }
        .padding(18)
        .background(Color(white: 0.08))
    }

    private func exportToPhotos(asWallpaper: Bool) {
        Task { @MainActor in
            let content = wallPosterView(asWallpaper: asWallpaper)
                .frame(width: 390, height: asWallpaper ? 844 : nil)
            let renderer = ImageRenderer(content: content)
            renderer.scale = 3.0
            guard let uiImage = renderer.uiImage else { return }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            if status == .authorized || status == .limited {
                UIImageWriteToSavedPhotosAlbum(uiImage, nil, nil, nil)
                exportStatus = asWallpaper ? "已保存 9:19.5 高清手机壁纸到系统相册" : "已保存高清唱片墙海报到系统相册"
            } else {
                exportStatus = "未授予相册写入权限，请在系统设置中开启"
            }
        }
    }
}
