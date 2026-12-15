import Photos
import SwiftUI

struct ListeningStatsSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var totals: (millis: Int64, plays: Int, uniqueSongs: Int) = (0, 0, 0)
    @State private var dayBuckets: [ListeningDayBucket] = []
    @State private var hourly: [HourlyBucket] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        statCard(value: String(format: "%.1f h", Double(totals.millis) / 3_600_000.0), label: "累计时长")
                        statCard(value: "\(totals.plays)", label: "播放次数")
                        statCard(value: "\(totals.uniqueSongs)", label: "不同歌曲")
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("听歌日历 · 最近 16 周").font(.headline)
                        let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 16)
                        LazyVGrid(columns: cols, spacing: 4) {
                            ForEach(0..<112, id: \.self) { idx in
                                let lvl = idx < dayBuckets.count ? min(4, Int(dayBuckets[idx].totalMillis / 600_000) + 1) : 0
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(lvl == 0 ? Color.secondary.opacity(0.16) : Color.accentColor.opacity(0.25 * Double(lvl)))
                                    .aspectRatio(1, contentMode: .fit)
                            }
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
                }
                .padding()
            }
            .navigationTitle("听歌统计")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .task {
                totals = await LibraryDatabase.shared.fetchTotals()
                dayBuckets = await LibraryDatabase.shared.fetch16WeekHeatmap()
                hourly = await LibraryDatabase.shared.fetchHourlyDistribution()
            }
        }
    }

    private func statCard(value: String, label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title3.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct RecordWallSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var layout: RecordWallLayout = .collage
    @State private var columnsCount = 3
    @State private var exportStatus: String?
    @State private var wallTracks: [Track] = DemoSeedTracks.all

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("版式", selection: $layout) {
                        ForEach(RecordWallLayout.allCases) { l in Text(l.rawValue).tag(l) }
                    }
                    .pickerStyle(.segmented)

                    Stepper("展示列数：\(columnsCount) 列", value: $columnsCount, in: 3...4)

                    wallPosterView
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    if let exportStatus {
                        Text(exportStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("我的唱片墙")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存相册") { exportToPhotos() }
                }
            }
            .task {
                let favs = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.favoritesPlaylistID)
                let aud = await LibraryDatabase.shared.fetchSongs(playlistID: LibraryDatabase.auditionPlaylistID)
                let merged = favs + aud
                if !merged.isEmpty {
                    wallTracks = merged
                }
            }
        }
    }

    private var wallPosterView: some View {
        let items = wallTracks.count >= 8 ? wallTracks : (wallTracks + wallTracks)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("NLmusic · 我的唱片墙").font(.headline).foregroundStyle(.white)
                Text("聆听珍藏 · \(layout.rawValue)").font(.caption).foregroundStyle(.white.opacity(0.65))
            }
            let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: columnsCount)
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(Array(items.prefix(columnsCount == 3 ? 6 : 8).enumerated()), id: \.offset) { _, track in
                    AlbumArtworkView(track: track, cornerRadius: 10)
                        .aspectRatio(1, contentMode: .fit)
                }
            }
        }
        .padding(16)
        .background(Color(white: 0.08))
    }

    private func exportToPhotos() {
        Task { @MainActor in
            let renderer = ImageRenderer(content: wallPosterView.frame(width: 360))
            renderer.scale = 3.0
            guard let uiImage = renderer.uiImage else { return }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            if status == .authorized || status == .limited {
                UIImageWriteToSavedPhotosAlbum(uiImage, nil, nil, nil)
                exportStatus = "已保存高清唱片墙海报到系统相册"
            } else {
                exportStatus = "未授予相册写入权限，请在系统设置中开启"
            }
        }
    }
}
