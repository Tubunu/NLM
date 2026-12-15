import SwiftUI

struct RootShellView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.horizontalSizeClass) private var hSizeClass

    @State private var selectedTab: AppTab = .home
    @State private var showFullPlayer = false
    @State private var showSearchSheet = false
    @State private var showShazamSheet = false
    @State private var showSourceSettings = false
    @Namespace private var tabNamespace

    var body: some View {
        ZStack(alignment: .bottom) {
            AmbientMeshBackground(
                paletteHex: audio.currentTrack.paletteHex,
                showRings: false,
                energy: audio.currentEnergy
            )

            Group {
                if hSizeClass == .regular {
                    NavigationSplitView {
                        List(AppTab.allCases, selection: Binding(
                            get: { selectedTab },
                            set: { if let val = $0 { selectedTab = val } }
                        )) { tab in
                            Label(tab.rawValue, systemImage: tab.sfSymbol)
                        }
                        .navigationTitle("NLmusic")
                    } detail: {
                        tabContent
                    }
                } else {
                    tabContent
                }
            }

            if hSizeClass != .regular {
                bottomFloatingDock
            }

            if let toast = audio.playbackStatusToast {
                VStack {
                    Button {
                        if audio.needsSourceImportPrompt {
                            showSourceSettings = true
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: audio.needsSourceImportPrompt ? "puzzlepiece.extension" : "waveform")
                                .font(.system(size: 13, weight: .semibold))
                            Text(toast)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(2)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .nlLiquidGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 52)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if prefs.showFPSHud {
                VStack {
                    HStack {
                        Spacer()
                        FPSDebugOverlay()
                            .padding(.top, 8)
                            .padding(.trailing, 14)
                    }
                    Spacer()
                }
            }
        }
        .fullScreenCover(isPresented: $showFullPlayer) {
            FullPlayerView()
        }
        .sheet(isPresented: $showSearchSheet) {
            GlobalSearchSheetView(onOpenSources: {
                showSearchSheet = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    showSourceSettings = true
                }
            })
        }
        .sheet(isPresented: $showShazamSheet) {
            ShazamRecognitionSheetView()
        }
        .sheet(isPresented: $showSourceSettings) {
            SourceSettingsView()
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .home:
            HomeView(
                onOpenShazam: { showShazamSheet = true },
                onOpenMine: { selectedTab = .mine },
                onOpenSources: { showSourceSettings = true }
            )
        case .swipe:
            SwipeFeedView(onOpenSources: { showSourceSettings = true })
        case .mine:
            MineView()
        case .settings:
            SettingsView(onOpenSources: { showSourceSettings = true })
        }
    }

    private var bottomFloatingDock: some View {
        VStack(spacing: 8) {
            // Floating MiniPlayer
            Button {
                showFullPlayer = true
            } label: {
                HStack(spacing: 10) {
                    AlbumArtworkView(track: audio.currentTrack, cornerRadius: 9)
                        .frame(width: 38, height: 38)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(audio.currentTrack.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        let idx = audio.activeLyricIndex
                        let lyricLine = audio.currentLyrics.lines.indices.contains(idx)
                            ? audio.currentLyrics.lines[idx].plainText
                            : audio.currentTrack.artist
                        Text("\(audio.currentTrack.artist) · \(lyricLine)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if audio.isResolvingSource || audio.isBuffering {
                        ProgressView()
                            .controlSize(.mini)
                    }

                    Button {
                        audio.togglePlayPause()
                    } label: {
                        Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                    }

                    Button {
                        audio.next()
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 54)
                .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), interactive: true)
            }
            .buttonStyle(.plain)

            // Split Bottom Row: 4-Tab Pill + Separated Circular Search Orb
            HStack(spacing: 9) {
                HStack(spacing: 0) {
                    ForEach(AppTab.allCases) { tab in
                        let isSelected = selectedTab == tab
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                                selectedTab = tab
                            }
                        } label: {
                            VStack(spacing: 2) {
                                Image(systemName: tab.sfSymbol)
                                    .font(.system(size: 17, weight: .semibold))
                                if !prefs.tabBarIconsOnly {
                                    Text(tab.rawValue)
                                        .font(.system(size: 10, weight: .semibold))
                                }
                            }
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(.white.opacity(0.18))
                                        .overlay(Capsule().strokeBorder(.white.opacity(0.36), lineWidth: 0.5))
                                        .matchedGeometryEffect(id: "TAB_LENS", in: tabNamespace)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .frame(height: 58)
                .nlLiquidGlass(in: Capsule(), interactive: true)

                Button {
                    showSearchSheet = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 58, height: 58)
                        .nlLiquidGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
            }
            .nlGlassContainer(spacing: 9)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
    }
}
