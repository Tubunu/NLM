import SwiftUI

struct SwipeFeedView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    let onOpenSources: () -> Void

    @State private var feedMode: SwipeFeedMode = .recommended
    @State private var feedLyricMode: LyricVisualMode = .amll
    @State private var showEQ = false
    @State private var showComments = false
    @State private var showSourceSwitch = false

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
        .gesture(
            DragGesture(minimumDistance: 36)
                .onEnded { value in
                    if value.translation.height < -40 { audio.next() }
                    else if value.translation.height > 40 { audio.previous() }
                }
        )
        .sheet(isPresented: $showEQ) { EqualizerSheetView() }
        .sheet(isPresented: $showComments) { CommentsSheetView(track: audio.currentTrack) }
        .sheet(isPresented: $showSourceSwitch) { SourceSwitchResolverSheet() }
    }

    private var topModeBar: some View {
        HStack {
            HStack(spacing: 14) {
                ForEach(SwipeFeedMode.allCases) { mode in
                    Button {
                        feedMode = mode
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

        return VStack(alignment: .leading, spacing: 18) {
            AlbumArtworkView(track: audio.currentTrack, cornerRadius: 20)
                .frame(width: 164, height: 164)
                .shadow(color: .black.opacity(0.4), radius: 22, y: 12)

            VStack(alignment: .leading, spacing: 3) {
                Text(audio.currentTrack.title)
                    .font(.system(size: 22, weight: .bold))
                Text("\(audio.currentTrack.artist) · \(audio.activeQuality.shortBadge)")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(line?.plainText ?? audio.currentTrack.title)
                    .font(.system(size: 23, weight: .bold))
                    .lineSpacing(3)
                if let trans = line?.translation {
                    Text(trans)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.secondary)
                }
                Text("刷歌动效：\(feedLyricMode.rawValue)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 10) {
                Button { audio.previous() } label: {
                    Label("上一首推荐", systemImage: "chevron.up")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .nlLiquidGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)

                Button { audio.next() } label: {
                    Label("下一首推荐", systemImage: "chevron.down")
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
            VStack(spacing: 14) {
                railButton(
                    icon: audio.isCurrentFavorite ? "heart.fill" : "heart",
                    tint: audio.isCurrentFavorite ? .red : .primary,
                    label: "收藏",
                    action: audio.toggleFavoriteCurrent
                )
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
