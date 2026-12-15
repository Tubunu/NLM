import Foundation

enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case home = "首页"
    case swipe = "刷歌"
    case mine = "我的"
    case settings = "设置"

    var id: String { rawValue }
    var sfSymbol: String {
        switch self {
        case .home: return "house.fill"
        case .swipe: return "music.note.tv"
        case .mine: return "person.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

enum AudioQuality: String, CaseIterable, Codable, Identifiable, Sendable {
    case standard = "STANDARD"
    case high = "HIGH"
    case lossless = "LOSSLESS"
    case hires = "HIRES"
    case atmos = "ATMOS"
    case atmosPlus = "ATMOS_PLUS"
    case master = "MASTER"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .standard: return "标准 · 128 kbps"
        case .high: return "较高 · 320 kbps"
        case .lossless: return "无损 · FLAC"
        case .hires: return "Hi-Res · 96kHz"
        case .atmos: return "全景声 · Spatial"
        case .atmosPlus: return "臻品全景声 2.0"
        case .master: return "母带 · 24bit"
        }
    }
    var shortBadge: String {
        switch self {
        case .standard: return "STD 128K"
        case .high: return "HQ 320K"
        case .lossless: return "LOSSLESS"
        case .hires: return "HI-RES"
        case .atmos: return "SPATIAL"
        case .atmosPlus: return "ATMOS+"
        case .master: return "MASTER"
        }
    }
    var fallbackOrder: [AudioQuality] {
        switch self {
        case .master: return [.master, .atmosPlus, .atmos, .hires, .lossless, .high, .standard]
        case .atmosPlus: return [.atmosPlus, .atmos, .hires, .lossless, .high, .standard]
        case .atmos: return [.atmos, .hires, .lossless, .high, .standard]
        case .hires: return [.hires, .lossless, .high, .standard]
        case .lossless: return [.lossless, .high, .standard]
        case .high: return [.high, .standard]
        case .standard: return [.standard]
        }
    }
}

enum PlayerBackgroundStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case coverFluid = "封面流体"
    case blur = "沉浸模糊"
    case rings = "年轮扩散"
    case wave = "动感波光"
    case aurora = "虹光"
    case solid = "深邃纯色"

    var id: String { rawValue }
}

enum DropLyricStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case word = "逐字掉落"
    case line = "整句坠落"

    var id: String { rawValue }
}

enum LoopMode: String, CaseIterable, Codable, Sendable {
    case list
    case single
    case shuffle

    var sfSymbol: String {
        switch self {
        case .list: return "repeat"
        case .single: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }
    var displayName: String {
        switch self {
        case .list: return "列表循环"
        case .single: return "单曲循环"
        case .shuffle: return "随机播放"
        }
    }
    func next() -> LoopMode {
        switch self {
        case .list: return .single
        case .single: return .shuffle
        case .shuffle: return .list
        }
    }
}

enum LyricVisualMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case cover = "封面"
    case amll = "AMLL逐字"
    case vinyl = "黑胶唱片"
    case giant = "巨幕"
    case drop = "MiSide掉落"
    case star = "星潮·银河"
    case jump = "跳一跳"

    var id: String { rawValue }
}

enum HomePlaylistLayout: String, CaseIterable, Codable, Sendable {
    case grid2 = "宫格 · 2列"
    case grid3 = "宫格 · 3列"
    case list = "列表"

    func next() -> HomePlaylistLayout {
        switch self {
        case .grid2: return .grid3
        case .grid3: return .list
        case .list: return .grid2
        }
    }
}

enum SwipeFeedMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case recommended = "默认推荐"
    case fresh = "新鲜模式"
    case familiar = "熟悉模式"
    case scene = "听歌场景"

    var id: String { rawValue }
}

enum SourceRunMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case localFirst = "本地/NAS优先"
    case autoBest = "自动优选换源"
    case customJSOnly = "仅自定义JS"

    var id: String { rawValue }
}

enum ThemeMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system = "跟随系统"
    case dark = "深色 OLED"
    case light = "浅色高透"

    var id: String { rawValue }
}

enum AccentPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case appleRed = "绯红"
    case amber = "奶龙黄"
    case lilac = "丁香紫"
    case sky = "晴空蓝"
    case emerald = "经典绿"
    case coverDynamic = "封面取色"

    var id: String { rawValue }
}

enum RecordWallLayout: String, CaseIterable, Identifiable, Codable, Sendable {
    case collage = "错落拼贴"
    case grid = "经典方格"
    case poster = "唱片海报"

    var id: String { rawValue }
}

struct Track: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var durationMs: Int
    var platform: String
    var sourceID: String
    var sourceLabel: String
    var quality: AudioQuality
    var streamURL: String?
    var coverURL: String?
    var localBookmarkData: Data?
    var paletteHex: [String]
    var inlineLyrics: String?
    var extraMeta: [String: String]

    var songKey: String { "\(platform):\(id)" }
    var durationSeconds: Double { max(1, Double(durationMs) / 1000.0) }

    static let idlePlaceholder = Track(
        id: "nl_idle",
        title: "暂无播放",
        artist: "从首页或搜索选歌播放",
        album: "",
        durationMs: 0,
        platform: "",
        sourceID: "",
        sourceLabel: "未选择曲目",
        quality: .standard,
        streamURL: nil,
        coverURL: nil,
        localBookmarkData: nil,
        paletteHex: ["#1E3A5F", "#4B3B6B", "#8ECAE6"],
        inlineLyrics: nil
    )

    init(
        id: String,
        title: String,
        artist: String,
        album: String,
        durationMs: Int,
        platform: String,
        sourceID: String,
        sourceLabel: String,
        quality: AudioQuality,
        streamURL: String?,
        coverURL: String?,
        localBookmarkData: Data?,
        paletteHex: [String],
        inlineLyrics: String?,
        extraMeta: [String: String] = [:]
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.durationMs = durationMs
        self.platform = platform
        self.sourceID = sourceID
        self.sourceLabel = sourceLabel
        self.quality = quality
        self.streamURL = streamURL
        self.coverURL = coverURL
        self.localBookmarkData = localBookmarkData
        self.paletteHex = paletteHex
        self.inlineLyrics = inlineLyrics
        self.extraMeta = extraMeta
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        artist = try c.decode(String.self, forKey: .artist)
        album = try c.decode(String.self, forKey: .album)
        durationMs = try c.decode(Int.self, forKey: .durationMs)
        platform = try c.decode(String.self, forKey: .platform)
        sourceID = try c.decode(String.self, forKey: .sourceID)
        sourceLabel = try c.decode(String.self, forKey: .sourceLabel)
        quality = try c.decode(AudioQuality.self, forKey: .quality)
        streamURL = try c.decodeIfPresent(String.self, forKey: .streamURL)
        coverURL = try c.decodeIfPresent(String.self, forKey: .coverURL)
        localBookmarkData = try c.decodeIfPresent(Data.self, forKey: .localBookmarkData)
        paletteHex = try c.decode([String].self, forKey: .paletteHex)
        inlineLyrics = try c.decodeIfPresent(String.self, forKey: .inlineLyrics)
        extraMeta = try c.decodeIfPresent([String: String].self, forKey: .extraMeta) ?? [:]
    }
}

struct Playlist: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var platform: String
    var coverURL: String
    var isAccountSynced: Bool = false
    var trackCount: Int = 0
}

enum VoiceRole: String, Codable, Sendable {
    case female = "女"
    case male = "男"
    case duet = "合"
}

struct LyricWord: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var text: String
    var startMs: Int
    var durationMs: Int
    var isSustained: Bool { durationMs >= 650 }
}

struct LyricLine: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var startMs: Int
    var endMs: Int
    var role: VoiceRole?
    var words: [LyricWord]
    var translation: String?
    var romanization: String?

    var plainText: String { words.map(\.text).joined() }
}

struct LyricDocument: Codable, Sendable {
    enum SourceKind: String, Codable, Sendable {
        case embedded = "内嵌歌词"
        case platform = "平台歌词"
        case lrclib = "LRCLIB"
        case demo = "内置歌词"
    }
    var source: SourceKind
    var lines: [LyricLine]
    var hasWordTiming: Bool

    static let empty = LyricDocument(source: .platform, lines: [], hasWordTiming: false)
}

struct SourcePlatformLatency: Identifiable, Codable, Hashable, Sendable {
    var id: String { channel }
    var channel: String
    var passed: Bool
    var latencyMs: Int?
    var message: String
}

struct SourceScript: Identifiable, Codable, Hashable, Sendable {
    var id: String
    var name: String
    var kindLabel: String
    var originURL: String?
    var version: String
    var sha256: String
    var enabled: Bool
    var removable: Bool
    var lastLatencyMs: Int?
    var statusText: String
    var localScriptCode: String?
    var platformStatuses: [SourcePlatformLatency]
    var descriptionText: String?
    var supportedQualities: [String: [String]]
    var crossPlatformOrder: [String]
    var bundleRemoteSources: [String]
    var bundleCloudServers: [String]

    init(
        id: String,
        name: String,
        kindLabel: String,
        originURL: String?,
        version: String,
        sha256: String,
        enabled: Bool,
        removable: Bool,
        lastLatencyMs: Int?,
        statusText: String,
        localScriptCode: String?,
        platformStatuses: [SourcePlatformLatency],
        descriptionText: String? = nil,
        supportedQualities: [String: [String]] = [:],
        crossPlatformOrder: [String] = [],
        bundleRemoteSources: [String] = [],
        bundleCloudServers: [String] = []
    ) {
        self.id = id
        self.name = name
        self.kindLabel = kindLabel
        self.originURL = originURL
        self.version = version
        self.sha256 = sha256
        self.enabled = enabled
        self.removable = removable
        self.lastLatencyMs = lastLatencyMs
        self.statusText = statusText
        self.localScriptCode = localScriptCode
        self.platformStatuses = platformStatuses
        self.descriptionText = descriptionText
        self.supportedQualities = supportedQualities
        self.crossPlatformOrder = crossPlatformOrder
        self.bundleRemoteSources = bundleRemoteSources
        self.bundleCloudServers = bundleCloudServers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kindLabel = try c.decode(String.self, forKey: .kindLabel)
        originURL = try c.decodeIfPresent(String.self, forKey: .originURL)
        version = try c.decode(String.self, forKey: .version)
        sha256 = try c.decode(String.self, forKey: .sha256)
        enabled = try c.decode(Bool.self, forKey: .enabled)
        removable = try c.decode(Bool.self, forKey: .removable)
        lastLatencyMs = try c.decodeIfPresent(Int.self, forKey: .lastLatencyMs)
        statusText = try c.decode(String.self, forKey: .statusText)
        localScriptCode = try c.decodeIfPresent(String.self, forKey: .localScriptCode)
        platformStatuses = try c.decode([SourcePlatformLatency].self, forKey: .platformStatuses)
        descriptionText = try c.decodeIfPresent(String.self, forKey: .descriptionText)
        supportedQualities = try c.decodeIfPresent([String: [String]].self, forKey: .supportedQualities) ?? [:]
        crossPlatformOrder = try c.decodeIfPresent([String].self, forKey: .crossPlatformOrder) ?? []
        bundleRemoteSources = try c.decodeIfPresent([String].self, forKey: .bundleRemoteSources) ?? []
        bundleCloudServers = try c.decodeIfPresent([String].self, forKey: .bundleCloudServers) ?? []
    }
}

struct SourceAttempt: Identifiable, Hashable, Sendable {
    var id: String = UUID().uuidString
    var stage: String
    var providerName: String
    var passed: Bool
    var latencyMs: Int
    var detail: String
}

struct ResolvedAudioStream: Sendable {
    var url: URL
    var quality: AudioQuality
    var sourceID: String
    var sourceLabel: String
    var isPreview: Bool
    var verifiedDurationSec: Double?
    var httpHeaders: [String: String] = [:]
    var resolvedChannel: String? = nil
}

struct LXUserApiBundleV2: Codable, Sendable {
    struct Meta: Codable, Sendable {
        var name: String?
        var description: String?
        var version: String?
        var author: String?
        var homepage: String?
        var lxApiVersion: String?
    }

    struct CloudParse: Codable, Sendable {
        var mirrors: [String]?
        var defaultServer: String?
    }

    struct HardcodedServers: Codable, Sendable {
        var remoteSources: [String]?
        var remoteSourceIndex: String?
        var thirdPartyCloudParse: CloudParse?
    }

    struct CrossPlatform: Codable, Sendable {
        var providers: [String]?
    }

    var schema: String?
    var meta: Meta?
    var hardcodedServers: HardcodedServers?
    var crossPlatform: CrossPlatform?
    var src: String
}

struct ImportedSourceSummary: Sendable {
    var scriptName: String
    var version: String
    var channels: [String]
    var companionRemoteSourcesCount: Int
    var isJSONBundle: Bool
}

struct PreferredSourceEntry: Codable, Hashable, Sendable {
    var originalKey: String
    var preferredSourceID: String
    var preferredTrack: Track
    var updatedAt: Int64
}

struct DownloadTask: Identifiable, Codable, Hashable, Sendable {
    enum Status: String, Codable, Sendable {
        case queued = "等待中"
        case downloading = "下载中"
        case tagging = "写入标签"
        case completed = "已完成"
        case failed = "失败"
    }
    var id: String
    var trackKey: String
    var title: String
    var artist: String
    var album: String
    var requestedQuality: AudioQuality
    var actualQuality: AudioQuality?
    var status: Status
    var progress: Double
    var localRelativePath: String?
    var errorMessage: String?
    var createdAt: Int64
    var resolvedURLString: String? = nil
    var trackSnapshot: Track? = nil
}

struct TopSongStat: Identifiable, Hashable, Sendable {
    var id: String { trackKey }
    var trackKey: String
    var title: String
    var artist: String
    var platform: String
    var totalMillis: Int64
    var totalPlays: Int
}

struct AlbumDetail: Identifiable, Sendable {
    var id: String
    var name: String
    var artist: String
    var coverURL: String
    var description: String
    var publishDate: String
    var tracks: [Track]
}

struct PersistedPlaybackState: Codable, Sendable {
    var queue: [Track]
    var currentIndex: Int
    var currentTime: Double
}

struct ListeningDayBucket: Identifiable, Hashable, Sendable {
    var id: String { day }
    var day: String
    var totalMillis: Int64
    var totalPlays: Int
}

struct HourlyBucket: Identifiable, Hashable, Sendable {
    var id: Int { hour }
    var hour: Int
    var totalMillis: Int64
}

struct BackupPayloadV3: Codable, Sendable {
    var version: Int
    var exportedAtMs: Int64
    var deviceDigest: String
    var playlists: [Playlist]
    var playlistSongs: [String: [Track]]
    var preferredSources: [PreferredSourceEntry]
    var listeningRows: [ListeningRecordRow]
}

struct ListeningRecordRow: Codable, Hashable, Sendable {
    var day: String
    var hour: Int
    var trackKey: String
    var title: String
    var artist: String
    var platform: String
    var millis: Int64
    var plays: Int
}

struct RemoteServerConfig: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case navidrome = "Navidrome / OpenSubsonic"
        case webdav = "WebDAV"
    }
    var id: String
    var kind: Kind
    var name: String
    var baseURL: String
    var username: String
    var enabled: Bool
}

struct SongComment: Identifiable, Hashable, Sendable {
    var id: String
    var author: String
    var content: String
    var likes: Int
    var timeLabel: String
}
