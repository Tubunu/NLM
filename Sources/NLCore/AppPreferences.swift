import Foundation
import Observation

@MainActor
@Observable
final class AppPreferences {
    static let shared = AppPreferences()

    private let defaults: UserDefaults

    var themeMode: ThemeMode { didSet { defaults.set(themeMode.rawValue, forKey: "pref.themeMode") } }
    var accentPreset: AccentPreset { didSet { defaults.set(accentPreset.rawValue, forKey: "pref.accentPreset") } }
    var glassBlurRadius: Double { didSet { defaults.set(glassBlurRadius, forKey: "pref.glassBlurRadius") } }
    var tabBarIconsOnly: Bool { didSet { defaults.set(tabBarIconsOnly, forKey: "pref.tabBarIconsOnly") } }
    var uiScalePercent: Double { didSet { defaults.set(uiScalePercent, forKey: "pref.uiScalePercent") } }
    var showFPSHud: Bool { didSet { defaults.set(showFPSHud, forKey: "pref.showFPSHud") } }
    var pipLyricsEnabled: Bool { didSet { defaults.set(pipLyricsEnabled, forKey: "pref.pipLyricsEnabled") } }
    var dynamicIslandLyricsEnabled: Bool { didSet { defaults.set(dynamicIslandLyricsEnabled, forKey: "pref.dynamicIslandLyricsEnabled") } }

    var wifiQuality: AudioQuality { didSet { defaults.set(wifiQuality.rawValue, forKey: "pref.wifiQuality") } }
    var cellularQuality: AudioQuality { didSet { defaults.set(cellularQuality.rawValue, forKey: "pref.cellularQuality") } }
    var allowQualityFallback: Bool { didSet { defaults.set(allowQualityFallback, forKey: "pref.allowQualityFallback") } }
    var simultaneousPlayback: Bool { didSet { defaults.set(simultaneousPlayback, forKey: "pref.simultaneousPlayback") } }
    var pauseOnBluetoothDisconnect: Bool { didSet { defaults.set(pauseOnBluetoothDisconnect, forKey: "pref.pauseOnBluetoothDisconnect") } }
    var preloadNextTrack: Bool { didSet { defaults.set(preloadNextTrack, forKey: "pref.preloadNextTrack") } }

    var sourceRunMode: SourceRunMode { didSet { defaults.set(sourceRunMode.rawValue, forKey: "pref.sourceRunMode") } }
    var thirdPartyNetworkGuard: Bool { didSet { defaults.set(thirdPartyNetworkGuard, forKey: "pref.thirdPartyNetworkGuard") } }
    var autoFallbackSource: Bool { didSet { defaults.set(autoFallbackSource, forKey: "pref.autoFallbackSource") } }
    var allowPreviewPlayback: Bool { didSet { defaults.set(allowPreviewPlayback, forKey: "pref.allowPreviewPlayback") } }
    var remoteManifestURL: String { didSet { defaults.set(remoteManifestURL, forKey: "pref.remoteManifestURL") } }

    var showLyricTranslation: Bool { didSet { defaults.set(showLyricTranslation, forKey: "pref.showLyricTranslation") } }
    var showLyricRomanization: Bool { didSet { defaults.set(showLyricRomanization, forKey: "pref.showLyricRomanization") } }
    var amllDepthBlurEnabled: Bool { didSet { defaults.set(amllDepthBlurEnabled, forKey: "pref.amllDepthBlurEnabled") } }
    var amllSustainedWeightEnabled: Bool { didSet { defaults.set(amllSustainedWeightEnabled, forKey: "pref.amllSustainedWeightEnabled") } }
    var showAlbumRings: Bool { didSet { defaults.set(showAlbumRings, forKey: "pref.showAlbumRings") } }

    var downloadNamingTemplate: String { didSet { defaults.set(downloadNamingTemplate, forKey: "pref.downloadNamingTemplate") } }
    var embedArtworkOnDownload: Bool { didSet { defaults.set(embedArtworkOnDownload, forKey: "pref.embedArtworkOnDownload") } }
    var embedLyricsOnDownload: Bool { didSet { defaults.set(embedLyricsOnDownload, forKey: "pref.embedLyricsOnDownload") } }

    private init() {
        let groupDefaults = UserDefaults(suiteName: "group.com.personal.nlmusic") ?? .standard
        self.defaults = groupDefaults

        self.themeMode = ThemeMode(rawValue: groupDefaults.string(forKey: "pref.themeMode") ?? "") ?? .dark
        self.accentPreset = AccentPreset(rawValue: groupDefaults.string(forKey: "pref.accentPreset") ?? "") ?? .appleRed
        let blur = groupDefaults.double(forKey: "pref.glassBlurRadius")
        self.glassBlurRadius = blur > 0 ? blur : 32
        self.tabBarIconsOnly = groupDefaults.bool(forKey: "pref.tabBarIconsOnly")
        let scale = groupDefaults.double(forKey: "pref.uiScalePercent")
        self.uiScalePercent = scale >= 60 ? scale : 100
        self.showFPSHud = groupDefaults.bool(forKey: "pref.showFPSHud")
        self.pipLyricsEnabled = groupDefaults.bool(forKey: "pref.pipLyricsEnabled")
        self.dynamicIslandLyricsEnabled = groupDefaults.object(forKey: "pref.dynamicIslandLyricsEnabled") as? Bool ?? true

        self.wifiQuality = AudioQuality(rawValue: groupDefaults.string(forKey: "pref.wifiQuality") ?? "") ?? .lossless
        self.cellularQuality = AudioQuality(rawValue: groupDefaults.string(forKey: "pref.cellularQuality") ?? "") ?? .high
        self.allowQualityFallback = groupDefaults.object(forKey: "pref.allowQualityFallback") as? Bool ?? true
        self.simultaneousPlayback = groupDefaults.object(forKey: "pref.simultaneousPlayback") as? Bool ?? false
        self.pauseOnBluetoothDisconnect = groupDefaults.object(forKey: "pref.pauseOnBluetoothDisconnect") as? Bool ?? true
        self.preloadNextTrack = groupDefaults.object(forKey: "pref.preloadNextTrack") as? Bool ?? true

        self.sourceRunMode = SourceRunMode(rawValue: groupDefaults.string(forKey: "pref.sourceRunMode") ?? "") ?? .autoBest
        self.thirdPartyNetworkGuard = groupDefaults.object(forKey: "pref.thirdPartyNetworkGuard") as? Bool ?? true
        self.autoFallbackSource = groupDefaults.object(forKey: "pref.autoFallbackSource") as? Bool ?? true
        self.allowPreviewPlayback = groupDefaults.bool(forKey: "pref.allowPreviewPlayback")
        self.remoteManifestURL = groupDefaults.string(forKey: "pref.remoteManifestURL") ?? "https://sources.example.com/lx-v2-manifest.json"

        self.showLyricTranslation = groupDefaults.object(forKey: "pref.showLyricTranslation") as? Bool ?? true
        self.showLyricRomanization = groupDefaults.bool(forKey: "pref.showLyricRomanization")
        self.amllDepthBlurEnabled = groupDefaults.object(forKey: "pref.amllDepthBlurEnabled") as? Bool ?? true
        self.amllSustainedWeightEnabled = groupDefaults.object(forKey: "pref.amllSustainedWeightEnabled") as? Bool ?? true
        self.showAlbumRings = groupDefaults.bool(forKey: "pref.showAlbumRings")

        self.downloadNamingTemplate = groupDefaults.string(forKey: "pref.downloadNamingTemplate") ?? "{name} - {singer}"
        self.embedArtworkOnDownload = groupDefaults.object(forKey: "pref.embedArtworkOnDownload") as? Bool ?? true
        self.embedLyricsOnDownload = groupDefaults.object(forKey: "pref.embedLyricsOnDownload") as? Bool ?? true
    }
}
