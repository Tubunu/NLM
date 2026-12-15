import SwiftUI

struct LyricsStageRouterView: View {
    let mode: LyricVisualMode
    let audio: AudioPlaybackCoordinator
    let prefs: AppPreferences
    let onTapCoverLyrics: () -> Void
    let onOpenArtist: () -> Void

    var body: some View {
        switch mode {
        case .cover:
            CoverPortraitStageView(audio: audio, onTapLyrics: onTapCoverLyrics, onOpenArtist: onOpenArtist)
        case .amll:
            AMLLLyricsStageView(audio: audio, prefs: prefs)
        case .vinyl:
            VinylRecordStageView(audio: audio, prefs: prefs)
        case .giant:
            GiantScreenLyricStageView(audio: audio, prefs: prefs)
        case .drop:
            MiSideDropLyricStageView(audio: audio, prefs: prefs)
        case .star:
            StardriftGalaxyLyricStageView(audio: audio, prefs: prefs)
        case .jump:
            BeatJumpLyricStageView(audio: audio, prefs: prefs)
        }
    }
}

/// 竖屏固定上下排（原版默认封面舞台）
struct CoverPortraitStageView: View {
    let audio: AudioPlaybackCoordinator
    let onTapLyrics: () -> Void
    let onOpenArtist: () -> Void

    var body: some View {
        let idx = audio.activeLyricIndex
        let line1 = audio.currentLyrics.lines.indices.contains(idx) ? audio.currentLyrics.lines[idx].plainText : audio.currentTrack.title
        let line2 = audio.currentLyrics.lines.indices.contains(idx + 1) ? audio.currentLyrics.lines[idx + 1].plainText : audio.currentTrack.artist

        VStack(spacing: 18) {
            AlbumArtworkView(track: audio.currentTrack, cornerRadius: 22)
                .aspectRatio(1, contentMode: .fit)
                .frame(maxHeight: 280)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 12)

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(audio.currentTrack.title)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Button(action: onOpenArtist) {
                        Text("\(audio.currentTrack.artist) · \(audio.currentTrack.album)")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.68))
                            .lineLimit(1)
                    }
                }
                Spacer()
                Button(action: audio.toggleFavoriteCurrent) {
                    Image(systemName: audio.isCurrentFavorite ? "heart.fill" : "heart")
                        .font(.system(size: 22))
                        .foregroundStyle(audio.isCurrentFavorite ? Color.red : .white.opacity(0.85))
                }
            }

            Button(action: onTapLyrics) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(line1)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(line2)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .padding(.horizontal, 6)
    }
}

/// AMLL 逐字歌词（景深模糊 + 长音强调 + 读字光罩 + 对唱左右对齐 + 间奏提示 + 回到当前歌词）
struct AMLLLyricsStageView: View {
    let audio: AudioPlaybackCoordinator
    let prefs: AppPreferences
    @State private var userDragging = false

    var body: some View {
        let activeIdx = audio.activeLyricIndex
        let currentMs = Int(audio.currentTime * 1000) + prefs.lyricOffsetMs
        let baseSize = CGFloat(prefs.lyricFontSize)

        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 20) {
                        ForEach(Array(audio.currentLyrics.lines.enumerated()), id: \.element.id) { idx, line in
                            let dist = abs(idx - activeIdx)
                            let blurRadius: CGFloat = (prefs.amllDepthBlurEnabled && !userDragging && dist > 0) ? min(5.5, CGFloat(dist) * 1.45) : 0
                            let isDuetRight = line.role == .male
                            let hasInterludeAfter = (idx + 1 < audio.currentLyrics.lines.count)
                                && (audio.currentLyrics.lines[idx + 1].startMs - line.endMs >= 8_000)

                            VStack(alignment: isDuetRight ? .trailing : .leading, spacing: 4) {
                                HStack(spacing: 2) {
                                    ForEach(line.words) { word in
                                        let isSung = idx < activeIdx || (idx == activeIdx && currentMs >= word.startMs)
                                        let weight: Font.Weight = (isSung && word.isSustained && prefs.amllSustainedWeightEnabled) ? .black : (isSung ? .bold : .semibold)
                                        let isCurrentWord = (idx == activeIdx && currentMs >= word.startMs && currentMs <= word.startMs + word.durationMs)
                                        Text(word.text)
                                            .font(.system(size: idx == activeIdx ? baseSize : max(16, baseSize - 3), weight: weight))
                                            .foregroundStyle(isSung ? .white : .white.opacity(0.42))
                                            .shadow(color: (isCurrentWord && prefs.amllWordGlowEnabled) ? .white.opacity(0.65) : .clear, radius: 8)
                                            .scaleEffect(isSung && word.isSustained && prefs.amllSustainedWeightEnabled ? 1.04 : 1.0)
                                            .animation(.easeOut(duration: 0.2), value: isSung)
                                    }
                                }
                                if prefs.showLyricTranslation, let trans = line.translation {
                                    Text(trans)
                                        .font(.system(size: max(12, baseSize * 0.54)))
                                        .foregroundStyle(.white.opacity(0.62))
                                }
                                if prefs.showLyricRomanization, let roma = line.romanization {
                                    Text(roma)
                                        .font(.system(size: max(10, baseSize * 0.45)))
                                        .foregroundStyle(.white.opacity(0.42))
                                }

                                if hasInterludeAfter && idx == activeIdx && currentMs > line.endMs {
                                    HStack(spacing: 6) {
                                        ForEach(0..<3, id: \.self) { _ in
                                            Circle()
                                                .fill(.white.opacity(0.65))
                                                .frame(width: 6, height: 6)
                                        }
                                    }
                                    .padding(.top, 8)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: isDuetRight ? .trailing : .leading)
                            .blur(radius: blurRadius)
                            .opacity(idx == activeIdx ? 1.0 : max(0.26, 0.72 - Double(dist) * 0.16))
                            .id(idx)
                            .onTapGesture {
                                userDragging = false
                                audio.seek(to: Double(line.startMs) / 1000.0)
                            }
                        }
                    }
                    .padding(.vertical, 64)
                }
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { _ in userDragging = true }
                        .onEnded { _ in
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { userDragging = false }
                        }
                )
                .onChange(of: activeIdx) { _, newIdx in
                    if !userDragging {
                        withAnimation(.spring(duration: 0.45)) {
                            proxy.scrollTo(newIdx, anchor: .center)
                        }
                    }
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .black, location: 0.14),
                            .init(color: .black, location: 0.82),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                if userDragging {
                    Button {
                        userDragging = false
                        withAnimation(.spring(duration: 0.4)) {
                            proxy.scrollTo(activeIdx, anchor: .center)
                        }
                    } label: {
                        Label("回到当前歌词", systemImage: "scope")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .contentShape(Capsule())
                            .nlLiquidGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                }
            }
        }
    }
}

/// 黑胶唱片 + 机械唱臂 + 光泽/大小调节
struct VinylRecordStageView: View {
    let audio: AudioPlaybackCoordinator
    let prefs: AppPreferences

    var body: some View {
        let idx = audio.activeLyricIndex
        let line = audio.currentLyrics.lines.indices.contains(idx) ? audio.currentLyrics.lines[idx].plainText : audio.currentTrack.title
        let nextLine = audio.currentLyrics.lines.indices.contains(idx + 1) ? audio.currentLyrics.lines[idx + 1].plainText : ""
        let discSize = 224.0 * prefs.vinylDiscScale

        VStack(spacing: 18) {
            ZStack(alignment: .topTrailing) {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                    let angle = audio.isPlaying ? tl.date.timeIntervalSinceReferenceDate * 24.0 : 0
                    ZStack {
                        Circle()
                            .fill(
                                prefs.vinylGlossEnabled
                                    ? AngularGradient(colors: [.white.opacity(0.11), .clear, .white.opacity(0.08), .clear], center: .center)
                                    : AngularGradient(colors: [.clear, .clear], center: .center)
                            )
                            .background(Circle().fill(Color(white: 0.08)))
                            .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                            .frame(width: discSize, height: discSize)

                        AlbumArtworkView(track: audio.currentTrack, cornerRadius: discSize * 0.24)
                            .frame(width: discSize * 0.45, height: discSize * 0.45)
                    }
                    .rotationEffect(.degrees(angle))
                }

                if prefs.vinylTonearmEnabled {
                    Capsule()
                        .fill(LinearGradient(colors: [.white, .gray], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 82, height: 9)
                        .rotationEffect(.degrees(audio.isPlaying ? -6 : -28), anchor: .trailing)
                        .animation(.spring(duration: 0.55), value: audio.isPlaying)
                        .offset(x: 6, y: 12)
                }
            }

            VStack(spacing: 4) {
                Text(line)
                    .font(.system(size: max(16, CGFloat(prefs.lyricFontSize) * 0.78), weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                if !nextLine.isEmpty {
                    Text(nextLine)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// 巨幕排版动效
struct GiantScreenLyricStageView: View {
    let audio: AudioPlaybackCoordinator
    let prefs: AppPreferences

    var body: some View {
        let idx = audio.activeLyricIndex
        let line = audio.currentLyrics.lines.indices.contains(idx) ? audio.currentLyrics.lines[idx] : nil
        let mainText = line?.plainText ?? audio.currentTrack.title
        let heavyToken = line?.words.max(by: { $0.durationMs < $1.durationMs })?.text ?? line?.words.last?.text ?? mainText

        ZStack(alignment: .leading) {
            Text(heavyToken)
                .font(.system(size: 74, weight: .black))
                .foregroundStyle(.white.opacity(0.08))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .offset(y: -48)

            VStack(alignment: .leading, spacing: 14) {
                Text(mainText)
                    .font(.system(size: max(26, CGFloat(prefs.lyricFontSize) + 8), weight: .black))
                    .foregroundStyle(.white)
                    .lineSpacing(4)
                Text(line?.translation ?? audio.currentTrack.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.16), in: Capsule())
            }
        }
        .padding(.horizontal, 12)
    }
}

/// MiSide 物理重力掉落（支持整句坠落与逐字掉落）
struct MiSideDropLyricStageView: View {
    let audio: AudioPlaybackCoordinator
    let prefs: AppPreferences

    var body: some View {
        let idx = audio.activeLyricIndex
        let line = audio.currentLyrics.lines.indices.contains(idx) ? audio.currentLyrics.lines[idx] : nil
        let chars = Array(line?.plainText ?? audio.currentTrack.title).map(String.init)
        let currentMs = Int(audio.currentTime * 1000) + prefs.lyricOffsetMs
        let progress = line.map { Double(max(0, currentMs - $0.startMs)) / Double(max(1, $0.endMs - $0.startMs)) } ?? 0
        let fallenCount = prefs.dropLyricStyle == .line
            ? (progress >= 0.85 ? chars.count : 0)
            : Int(min(1.0, progress) * Double(chars.count))

        VStack {
            Text("GRAVITY DROP · \(prefs.dropLyricStyle.rawValue)")
                .font(.system(size: 11, weight: .bold))
                .tracking(1.6)
                .foregroundStyle(.white.opacity(0.45))

            Spacer()

            HStack(spacing: 1) {
                ForEach(Array(chars.enumerated()), id: \.offset) { ci, ch in
                    let fallen = ci < fallenCount
                    Text(ch)
                        .font(.system(size: max(20, CGFloat(prefs.lyricFontSize)), weight: .heavy))
                        .foregroundStyle(.white.opacity(fallen ? 0.24 : 1.0))
                        .offset(y: fallen ? 120 : 0)
                        .rotationEffect(.degrees(fallen ? 10 : 0))
                        .animation(.spring(response: 0.45, dampingFraction: 0.62), value: fallen)
                }
            }

            Spacer()

            Divider().background(.white.opacity(0.25))
            Text(audio.currentLyrics.lines.indices.contains(max(0, idx - 1)) ? audio.currentLyrics.lines[max(0, idx - 1)].plainText : "")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 6)
        }
        .padding(16)
    }
}

/// 星潮·银河（响度驱动 Canvas 粒子）
struct StardriftGalaxyLyricStageView: View {
    let audio: AudioPlaybackCoordinator
    let prefs: AppPreferences

    var body: some View {
        let idx = audio.activeLyricIndex
        let text = audio.currentLyrics.lines.indices.contains(idx) ? audio.currentLyrics.lines[idx].plainText : audio.currentTrack.title
        let starCount = max(16, min(120, prefs.starParticleCount))

        ZStack {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    for i in 0..<starCount {
                        let seed = Double(i) * 1.37
                        let x = ((sin(seed * 3.1) * 0.5 + 0.5) * size.width)
                        let yRaw = (cos(seed * 2.7) * 0.5 + 0.5) * size.height - t * (audio.isPlaying ? 18 : 3)
                        let y = yRaw.truncatingRemainder(dividingBy: max(1, size.height))
                        let finalY = y < 0 ? y + size.height : y
                        let radius = (1.2 + (seed.truncatingRemainder(dividingBy: 2.2))) * (1.0 + audio.currentEnergy * 0.8)
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: x, y: finalY, width: radius * 2, height: radius * 2)),
                            with: .color(.white.opacity(0.35 + 0.5 * abs(sin(t + seed))))
                        )
                    }
                }
            }

            Text(text)
                .font(.system(size: CGFloat(prefs.lyricFontSize), weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .white.opacity(0.45 + audio.currentEnergy * 0.4), radius: 14)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
    }
}

/// 跳一跳（低频拍点弹性跳跃）
struct BeatJumpLyricStageView: View {
    let audio: AudioPlaybackCoordinator
    let prefs: AppPreferences

    var body: some View {
        let idx = audio.activeLyricIndex
        let words = audio.currentLyrics.lines.indices.contains(idx) ? audio.currentLyrics.lines[idx].words : []
        let activeWordIdx = Int(audio.currentTime * 2.0) % max(1, words.count)

        HStack(spacing: 4) {
            ForEach(Array(words.enumerated()), id: \.element.id) { wi, word in
                let bouncing = audio.isPlaying && wi == activeWordIdx
                Text(word.text)
                    .font(.system(size: CGFloat(prefs.lyricFontSize), weight: .heavy))
                    .foregroundStyle(bouncing ? .white : .white.opacity(0.68))
                    .offset(y: bouncing ? -14 : 0)
                    .animation(.spring(response: 0.25, dampingFraction: 0.5), value: bouncing)
            }
        }
        .padding(.horizontal, 16)
    }
}
