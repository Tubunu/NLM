import SwiftUI

struct RootShellView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.horizontalSizeClass) private var hSizeClass

    @State private var selectedTab: AppTab = .home
    @State private var showFullPlayer = false
    @State private var showSearchSheet = false
    @State private var showShazamSheet = false
    @State private var showSourceSettings = false
    @Namespace private var tabNamespace

    var body: some View {
        ZStack(alignment: .bottom) {
            RootAmbientBackgroundView()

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

            RootToastOverlayView(onOpenSources: { showSourceSettings = true })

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
                .allowsHitTesting(false)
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

    private var tabContent: some View {
        ZStack {
            HomeView(
                onOpenShazam: { showShazamSheet = true },
                onOpenMine: { selectedTab = .mine },
                onOpenSources: { showSourceSettings = true }
            )
            .opacity(selectedTab == .home ? 1 : 0)
            .allowsHitTesting(selectedTab == .home)
            .accessibilityHidden(selectedTab != .home)
            .zIndex(selectedTab == .home ? 1 : 0)

            if selectedTab == .swipe {
                SwipeFeedView(onOpenSources: { showSourceSettings = true })
                    .zIndex(2)
            }

            MineView()
                .opacity(selectedTab == .mine ? 1 : 0)
                .allowsHitTesting(selectedTab == .mine)
                .accessibilityHidden(selectedTab != .mine)
                .zIndex(selectedTab == .mine ? 1 : 0)

            SettingsView(onOpenSources: { showSourceSettings = true })
                .opacity(selectedTab == .settings ? 1 : 0)
                .allowsHitTesting(selectedTab == .settings)
                .accessibilityHidden(selectedTab != .settings)
                .zIndex(selectedTab == .settings ? 1 : 0)
        }
    }

    private var bottomFloatingDock: some View {
        VStack(spacing: 8) {
            MiniPlayerDockView(
                onOpenPlayer: { showFullPlayer = true },
                onOpenSearch: { showSearchSheet = true }
            )

            // Split Bottom Row: 4-Tab Pill + Separated Circular Search Orb
            HStack(spacing: 9) {
                HStack(spacing: 0) {
                    ForEach(AppTab.allCases) { tab in
                        let isSelected = selectedTab == tab
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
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
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(.white.opacity(0.36), lineWidth: 0.5)
                                                .allowsHitTesting(false)
                                        )
                                        .matchedGeometryEffect(id: "TAB_LENS", in: tabNamespace)
                                }
                            }
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .frame(height: 58)
                .background {
                    Color.black.opacity(0.001)
                        .contentShape(Capsule())
                        .onTapGesture {}
                }
                .nlLiquidGlass(in: Capsule(), interactive: false)

                Button {
                    showSearchSheet = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 58, height: 58)
                        .contentShape(Circle())
                        .nlLiquidGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
            }
            .nlGlassContainer(spacing: 9)
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .background {
            // Absorb taps in gaps/margins around dock so nothing passes through to lists below
            Color.black.opacity(0.001)
                .ignoresSafeArea(edges: .bottom)
                .contentShape(Rectangle())
                .onTapGesture {}
        }
    }
}

private struct RootAmbientBackgroundView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio

    var body: some View {
        AmbientMeshBackground(
            paletteHex: audio.hasActiveTrack ? audio.currentTrack.paletteHex : Track.idlePlaceholder.paletteHex,
            showRings: false,
            energy: 0
        )
    }
}

private struct RootToastOverlayView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    let onOpenSources: () -> Void

    var body: some View {
        if let toast = audio.playbackStatusToast {
            VStack {
                Button {
                    if audio.needsSourceImportPrompt {
                        onOpenSources()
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
                    .contentShape(Capsule())
                    .nlLiquidGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)
                .padding(.top, 52)
                Spacer()
            }
            .padding(.horizontal, 18)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

private struct MiniPlayerDockView: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    let onOpenPlayer: () -> Void
    let onOpenSearch: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            AlbumArtworkView(track: audio.currentTrack, cornerRadius: 9)
                .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 1) {
                Text(audio.currentTrack.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if audio.hasActiveTrack {
                    let idx = audio.activeLyricIndex
                    let lyricLine = audio.currentLyrics.lines.indices.contains(idx)
                        ? audio.currentLyrics.lines[idx].plainText
                        : audio.currentTrack.artist
                    Text("\(audio.currentTrack.artist) · \(lyricLine)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Text(audio.currentTrack.artist)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if audio.isResolvingSource || audio.isBuffering {
                ProgressView()
                    .controlSize(.mini)
            }

            Button {
                if audio.hasActiveTrack {
                    audio.togglePlayPause()
                } else {
                    onOpenSearch()
                }
            } label: {
                Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                if audio.hasActiveTrack {
                    audio.next()
                } else {
                    onOpenSearch()
                }
            } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .frame(height: 54)
        .background {
            Color.black.opacity(0.001)
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .onTapGesture {
                    if audio.hasActiveTrack {
                        onOpenPlayer()
                    } else {
                        onOpenSearch()
                    }
                }
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), interactive: false)
    }
}
