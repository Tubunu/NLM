import Foundation
import Observation

@MainActor
@Observable
final class AppPreferences {
    static let shared = AppPreferences()

    private let defaults: UserDefaults

    var themeMode: ThemeMode { didSet { defaults.set(themeMode.rawValue, forKey: "pref.themeMode") } }
    var accentPreset: AccentPreset { didSet { defaults.set(accentPreset.rawValue, forKey: "pref.accentPreset") } }
    var playerBackgroundStyle: PlayerBackgroundStyle { didSet { defaults.set(playerBackgroundStyle.rawValue, forKey: "pref.playerBackgroundStyle") } }
    var glassBlurRadius: Double { didSet { defaults.set(glassBlurRadius, forKey: "pref.glassBlurRadius") } }
    var tabBarIconsOnly: Bool { didSet { defaults.set(tabBarIconsOnly, forKey: "pref.tabBarIconsOnly") } }
    var uiScalePercent: Double { didSet { defaults.set(uiScalePercent, forKey: "pref.uiScalePercent") } }
    var decorativeAnimationsEnabled: Bool { didSet { defaults.set(decorativeAnimationsEnabled, forKey: "pref.decorativeAnimationsEnabled") } }
    var showFPSHud: Bool { didSet { defaults.set(showFPSHud, forKey: "pref.showFPSHud") } }
    var pipLyricsEnabled: Bool { didSet { defaults.set(pipLyricsEnabled, forKey: "pref.pipLyricsEnabled") } }
    var dynamicIslandLyricsEnabled: Bool { didSet { defaults.set(dynamicIslandLyricsEnabled, forKey: "pref.dynamicIslandLyricsEnabled") } }

    var wifiQuality: AudioQuality { didSet { defaults.set(wifiQuality.rawValue, forKey: "pref.wifiQuality") } }
    var cellularQuality: AudioQuality { didSet { defaults.set(cellularQuality.rawValue, forKey: "pref.cellularQuality") } }
    var allowQualityFallback: Bool { didSet { defaults.set(allowQualityFallback, forKey: "pref.allowQualityFallback") } }
    var simultaneousPlayback: Bool { didSet { defaults.set(simultaneousPlayback, forKey: "pref.simultaneousPlayback") } }
    var pauseOnBluetoothDisconnect: Bool { didSet { defaults.set(pauseOnBluetoothDisconnect, forKey: "pref.pauseOnBluetoothDisconnect") } }
    var preloadNextTrack: Bool { didSet { defaults.set(preloadNextTrack, forKey: "pref.preloadNextTrack") } }
    var autoRecoverStall25s: Bool { didSet { defaults.set(autoRecoverStall25s, forKey: "pref.autoRecoverStall25s") } }
    var keepScreenAwakeInPlayer: Bool { didSet { defaults.set(keepScreenAwakeInPlayer, forKey: "pref.keepScreenAwakeInPlayer") } }
    var rememberPlaybackProgress: Bool { didSet { defaults.set(rememberPlaybackProgress, forKey: "pref.rememberPlaybackProgress") } }
    var bluetoothFullLyrics: Bool { didSet { defaults.set(bluetoothFullLyrics, forKey: "pref.bluetoothFullLyrics") } }

    var sourceRunMode: SourceRunMode { didSet { defaults.set(sourceRunMode.rawValue, forKey: "pref.sourceRunMode") } }
    var thirdPartyNetworkGuard: Bool { didSet { defaults.set(thirdPartyNetworkGuard, forKey: "pref.thirdPartyNetworkGuard") } }
    var autoFallbackSource: Bool { didSet { defaults.set(autoFallbackSource, forKey: "pref.autoFallbackSource") } }
    var allowPreviewPlayback: Bool { didSet { defaults.set(allowPreviewPlayback, forKey: "pref.allowPreviewPlayback") } }
    var remoteManifestURL: String { didSet { defaults.set(remoteManifestURL, forKey: "pref.remoteManifestURL") } }

    var showLyricTranslation: Bool { didSet { defaults.set(showLyricTranslation, forKey: "pref.showLyricTranslation") } }
    var showLyricRomanization: Bool { didSet { defaults.set(showLyricRomanization, forKey: "pref.showLyricRomanization") } }
    var amllDepthBlurEnabled: Bool { didSet { defaults.set(amllDepthBlurEnabled, forKey: "pref.amllDepthBlurEnabled") } }
    var amllSustainedWeightEnabled: Bool { didSet { defaults.set(amllSustainedWeightEnabled, forKey: "pref.amllSustainedWeightEnabled") } }
    var amllWordGlowEnabled: Bool { didSet { defaults.set(amllWordGlowEnabled, forKey: "pref.amllWordGlowEnabled") } }
    var showAlbumRings: Bool { didSet { defaults.set(showAlbumRings, forKey: "pref.showAlbumRings") } }
    var lyricFontSize: Double { didSet { defaults.set(lyricFontSize, forKey: "pref.lyricFontSize") } }
    var lyricOffsetMs: Int { didSet { defaults.set(lyricOffsetMs, forKey: "pref.lyricOffsetMs") } }
    var vinylTonearmEnabled: Bool { didSet { defaults.set(vinylTonearmEnabled, forKey: "pref.vinylTonearmEnabled") } }
    var vinylDiscScale: Double { didSet { defaults.set(vinylDiscScale, forKey: "pref.vinylDiscScale") } }
    var vinylGlossEnabled: Bool { didSet { defaults.set(vinylGlossEnabled, forKey: "pref.vinylGlossEnabled") } }
    var dropLyricStyle: DropLyricStyle { didSet { defaults.set(dropLyricStyle.rawValue, forKey: "pref.dropLyricStyle") } }
    var starParticleCount: Int { didSet { defaults.set(starParticleCount, forKey: "pref.starParticleCount") } }
    var swipeLyricMode: LyricVisualMode { didSet { defaults.set(swipeLyricMode.rawValue, forKey: "pref.swipeLyricMode") } }

    var saveSearchHistory: Bool { didSet { defaults.set(saveSearchHistory, forKey: "pref.saveSearchHistory") } }
    var showHotSearch: Bool { didSet { defaults.set(showHotSearch, forKey: "pref.showHotSearch") } }
    var deduplicateSearchResults: Bool { didSet { defaults.set(deduplicateSearchResults, forKey: "pref.deduplicateSearchResults") } }
    var searchHistory: [String] { didSet { defaults.set(searchHistory, forKey: "pref.searchHistory") } }

    var wifiBytesUsed: Int64 { didSet { defaults.set(wifiBytesUsed, forKey: "pref.wifiBytesUsed") } }
    var cellularBytesUsed: Int64 { didSet { defaults.set(cellularBytesUsed, forKey: "pref.cellularBytesUsed") } }

    var downloadNamingTemplate: String { didSet { defaults.set(downloadNamingTemplate, forKey: "pref.downloadNamingTemplate") } }
    var embedArtworkOnDownload: Bool { didSet { defaults.set(embedArtworkOnDownload, forKey: "pref.embedArtworkOnDownload") } }
    var embedLyricsOnDownload: Bool { didSet { defaults.set(embedLyricsOnDownload, forKey: "pref.embedLyricsOnDownload") } }

    private init() {
        let groupDefaults = UserDefaults(suiteName: "group.com.personal.nlmusic") ?? .standard
        self.defaults = groupDefaults

        self.themeMode = ThemeMode(rawValue: groupDefaults.string(forKey: "pref.themeMode") ?? "") ?? .dark
        self.accentPreset = AccentPreset(rawValue: groupDefaults.string(forKey: "pref.accentPreset") ?? "") ?? .appleRed
        self.playerBackgroundStyle = PlayerBackgroundStyle(rawValue: groupDefaults.string(forKey: "pref.playerBackgroundStyle") ?? "") ?? .coverFluid
        let blur = groupDefaults.double(forKey: "pref.glassBlurRadius")
        self.glassBlurRadius = blur > 0 ? blur : 32
        self.tabBarIconsOnly = groupDefaults.bool(forKey: "pref.tabBarIconsOnly")
        let scale = groupDefaults.double(forKey: "pref.uiScalePercent")
        self.uiScalePercent = scale >= 75 ? scale : 100
        self.decorativeAnimationsEnabled = groupDefaults.object(forKey: "pref.decorativeAnimationsEnabled") as? Bool ?? true
        self.showFPSHud = groupDefaults.bool(forKey: "pref.showFPSHud")
        self.pipLyricsEnabled = groupDefaults.bool(forKey: "pref.pipLyricsEnabled")
        self.dynamicIslandLyricsEnabled = groupDefaults.object(forKey: "pref.dynamicIslandLyricsEnabled") as? Bool ?? true

        self.wifiQuality = AudioQuality(rawValue: groupDefaults.string(forKey: "pref.wifiQuality") ?? "") ?? .lossless
        self.cellularQuality = AudioQuality(rawValue: groupDefaults.string(forKey: "pref.cellularQuality") ?? "") ?? .high
        self.allowQualityFallback = groupDefaults.object(forKey: "pref.allowQualityFallback") as? Bool ?? true
        self.simultaneousPlayback = groupDefaults.object(forKey: "pref.simultaneousPlayback") as? Bool ?? false
        self.pauseOnBluetoothDisconnect = groupDefaults.object(forKey: "pref.pauseOnBluetoothDisconnect") as? Bool ?? true
        self.preloadNextTrack = groupDefaults.object(forKey: "pref.preloadNextTrack") as? Bool ?? true
        self.autoRecoverStall25s = groupDefaults.object(forKey: "pref.autoRecoverStall25s") as? Bool ?? true
        self.keepScreenAwakeInPlayer = groupDefaults.object(forKey: "pref.keepScreenAwakeInPlayer") as? Bool ?? true
        self.rememberPlaybackProgress = groupDefaults.object(forKey: "pref.rememberPlaybackProgress") as? Bool ?? true
        self.bluetoothFullLyrics = groupDefaults.bool(forKey: "pref.bluetoothFullLyrics")

        self.sourceRunMode = SourceRunMode(rawValue: groupDefaults.string(forKey: "pref.sourceRunMode") ?? "") ?? .autoBest
        self.thirdPartyNetworkGuard = groupDefaults.object(forKey: "pref.thirdPartyNetworkGuard") as? Bool ?? true
        self.autoFallbackSource = groupDefaults.object(forKey: "pref.autoFallbackSource") as? Bool ?? true
        self.allowPreviewPlayback = groupDefaults.bool(forKey: "pref.allowPreviewPlayback")
        self.remoteManifestURL = groupDefaults.string(forKey: "pref.remoteManifestURL") ?? "https://sources.example.com/lx-v2-manifest.json"

        self.showLyricTranslation = groupDefaults.object(forKey: "pref.showLyricTranslation") as? Bool ?? true
        self.showLyricRomanization = groupDefaults.bool(forKey: "pref.showLyricRomanization")
        self.amllDepthBlurEnabled = groupDefaults.object(forKey: "pref.amllDepthBlurEnabled") as? Bool ?? true
        self.amllSustainedWeightEnabled = groupDefaults.object(forKey: "pref.amllSustainedWeightEnabled") as? Bool ?? true
        self.amllWordGlowEnabled = groupDefaults.object(forKey: "pref.amllWordGlowEnabled") as? Bool ?? true
        self.showAlbumRings = groupDefaults.bool(forKey: "pref.showAlbumRings")
        let fSize = groupDefaults.double(forKey: "pref.lyricFontSize")
        self.lyricFontSize = fSize >= 16 ? fSize : 24
        self.lyricOffsetMs = groupDefaults.integer(forKey: "pref.lyricOffsetMs")
        self.vinylTonearmEnabled = groupDefaults.object(forKey: "pref.vinylTonearmEnabled") as? Bool ?? true
        let vScale = groupDefaults.double(forKey: "pref.vinylDiscScale")
        self.vinylDiscScale = vScale >= 0.7 ? vScale : 1.0
        self.vinylGlossEnabled = groupDefaults.object(forKey: "pref.vinylGlossEnabled") as? Bool ?? true
        self.dropLyricStyle = DropLyricStyle(rawValue: groupDefaults.string(forKey: "pref.dropLyricStyle") ?? "") ?? .word
        let pCount = groupDefaults.integer(forKey: "pref.starParticleCount")
        self.starParticleCount = pCount > 0 ? pCount : 48
        self.swipeLyricMode = LyricVisualMode(rawValue: groupDefaults.string(forKey: "pref.swipeLyricMode") ?? "") ?? .amll

        self.saveSearchHistory = groupDefaults.object(forKey: "pref.saveSearchHistory") as? Bool ?? true
        self.showHotSearch = groupDefaults.object(forKey: "pref.showHotSearch") as? Bool ?? true
        self.deduplicateSearchResults = groupDefaults.bool(forKey: "pref.deduplicateSearchResults")
        self.searchHistory = groupDefaults.stringArray(forKey: "pref.searchHistory") ?? []

        self.wifiBytesUsed = Int64(groupDefaults.double(forKey: "pref.wifiBytesUsed"))
        self.cellularBytesUsed = Int64(groupDefaults.double(forKey: "pref.cellularBytesUsed"))

        self.downloadNamingTemplate = groupDefaults.string(forKey: "pref.downloadNamingTemplate") ?? "{name} - {singer}"
        self.embedArtworkOnDownload = groupDefaults.object(forKey: "pref.embedArtworkOnDownload") as? Bool ?? true
        self.embedLyricsOnDownload = groupDefaults.object(forKey: "pref.embedLyricsOnDownload") as? Bool ?? true
    }

    func addSearchHistory(_ term: String) {
        guard saveSearchHistory else { return }
        let clean = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        searchHistory.removeAll { $0 == clean }
        searchHistory.insert(clean, at: 0)
        if searchHistory.count > 20 {
            searchHistory = Array(searchHistory.prefix(20))
        }
    }

    func removeSearchHistory(_ term: String) {
        searchHistory.removeAll { $0 == term }
    }

    func clearSearchHistory() {
        searchHistory.removeAll()
    }

    func recordNetworkBytes(_ bytes: Int64, isCellular: Bool) {
        guard bytes > 0 else { return }
        if isCellular {
            cellularBytesUsed += bytes
        } else {
            wifiBytesUsed += bytes
        }
    }

    func resetNetworkStats() {
        wifiBytesUsed = 0
        cellularBytesUsed = 0
    }
}
