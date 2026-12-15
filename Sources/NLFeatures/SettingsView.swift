import SwiftUI

struct SettingsView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(SourceOrchestrator.self) private var sources

    let onOpenSources: () -> Void

    @State private var showAccountSheet = false
    @State private var showThemeSheet = false
    @State private var showPlaybackSheet = false
    @State private var showLyricSheet = false
    @State private var showStatsSheet = false
    @State private var showBackupSheet = false
    @State private var showStorageSheet = false
    @State private var showDownloadSheet = false
    @State private var showLogSheet = false

    var body: some View {
        @Bindable var bPrefs = prefs
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text("设置")
                    .font(.system(size: 32, weight: .bold))

                announcementCard

                sectionLabel("账号与音源")
                NLInsetGroup {
                    navRow(title: "账号设置", sub: "Navidrome · WebDAV 媒体服务器", icon: "person.crop.circle", color: .blue) { showAccountSheet = true }
                    navRow(title: "音源设置与解析", sub: "5 级瀑布流 · LX v2 JSC 沙箱 · 测速", icon: "chevron.left.forwardslash.chevron.right", color: .green, action: onOpenSources)
                }

                sectionLabel("外观与显示")
                NLInsetGroup {
                    navRow(title: "主题设置", sub: "iOS 27 液态玻璃 · 明暗外观 · 主题色", icon: "sun.max.fill", color: .purple) { showThemeSheet = true }
                    HStack(spacing: 12) {
                        NLSFBadge(systemName: "speedometer", color: .indigo)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("显示与帧率 HUD").font(.system(size: 14.5, weight: .medium))
                            Text("120Hz ProMotion 与内存占用浮窗").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: $bPrefs.showFPSHud).labelsHidden()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }

                sectionLabel("播放与歌词")
                NLInsetGroup {
                    navRow(title: "播放设置", sub: "Wi-Fi/蜂窝期望音质 · 音频焦点 · 蓝牙断连暂停", icon: "play.fill", color: .red) { showPlaybackSheet = true }
                    navRow(title: "歌词设置", sub: "AMLL 景深与长音 · 灵动岛 · 画中画悬浮歌词", icon: "quote.bubble", color: .pink) { showLyricSheet = true }
                }

                sectionLabel("数据与软件")
                NLInsetGroup {
                    navRow(title: "听歌统计", sub: "16 周热力图日历 · 24 小时时段分布", icon: "chart.bar.xaxis", color: .orange) { showStatsSheet = true }
                    navRow(title: "备份管理", sub: "兼容 Android v3.4 JSON 备份与检查点恢复", icon: "externaldrive.badge.icloud", color: .cyan) { showBackupSheet = true }
                    navRow(title: "存储空间管理", sub: "离线音频与缓存分类清理", icon: "internaldrive", color: .mint) { showStorageSheet = true }
                    navRow(title: "下载设置与任务", sub: "文件命名模板 · 标签/封面/歌词写入", icon: "arrow.down.circle.fill", color: .blue) { showDownloadSheet = true }
                    navRow(title: "关于软件与运行日志", sub: "NLmusic 3.4 · 脱敏运行日志导出", icon: "info.circle", color: .gray) { showLogSheet = true }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 150)
        }
        .sheet(isPresented: $showAccountSheet) { AccountServerSheetView() }
        .sheet(isPresented: $showThemeSheet) { ThemeSettingsSheetView() }
        .sheet(isPresented: $showPlaybackSheet) { PlaybackSettingsSheetView() }
        .sheet(isPresented: $showLyricSheet) { LyricSettingsSheetView() }
        .sheet(isPresented: $showStatsSheet) { ListeningStatsSheetView() }
        .sheet(isPresented: $showBackupSheet) { BackupRestoreSheetView() }
        .sheet(isPresented: $showStorageSheet) { StorageCleanupSheetView() }
        .sheet(isPresented: $showDownloadSheet) { DownloadTasksSheetView() }
        .sheet(isPresented: $showLogSheet) { RuntimeLogSheetView() }
    }

    private var announcementCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("公告").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.accentColor)
                Spacer()
                Text("v3.4 · iOS 26/27").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Text("纯原生 Swift 6 + SwiftUI Liquid Glass 架构，支持本地/NAS、LX v2 沙箱与跨端 JSON v3 备份互通。")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .nlLiquidGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .padding(.bottom, -10)
    }

    private func navRow(title: String, sub: String, icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                NLSFBadge(systemName: icon, color: color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 14.5, weight: .medium)).foregroundStyle(.primary)
                    Text(sub).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
    }
}

struct AccountServerSheetView: View {
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(\.dismiss) private var dismiss

    @State private var kind: RemoteServerConfig.Kind = .navidrome
    @State private var name = "家庭音乐 NAS"
    @State private var baseURL = "https://nas.example.com:4533"
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("添加媒体服务器 (Keychain 加密凭据)") {
                    Picker("协议类型", selection: $kind) {
                        Text("Navidrome / OpenSubsonic").tag(RemoteServerConfig.Kind.navidrome)
                        Text("WebDAV").tag(RemoteServerConfig.Kind.webdav)
                    }
                    TextField("服务器名称", text: $name)
                    TextField("HTTPS 地址", text: $baseURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                    TextField("用户名", text: $username)
                        .textInputAutocapitalization(.never)
                    SecureField("密码", text: $password)
                    Button("保存并启用") {
                        let cfg = RemoteServerConfig(id: UUID().uuidString, kind: kind, name: name, baseURL: baseURL, username: username, enabled: true)
                        sources.registerServer(cfg, password: password)
                        dismiss()
                    }
                }
                if !sources.servers.isEmpty {
                    Section("已配置服务器") {
                        ForEach(sources.servers) { srv in
                            VStack(alignment: .leading) {
                                Text(srv.name).font(.headline)
                                Text("\(srv.kind.rawValue) · \(srv.baseURL)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("账号设置")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

struct ThemeSettingsSheetView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                Section("明暗外观") {
                    Picker("外观模式", selection: $bPrefs.themeMode) {
                        ForEach(ThemeMode.allCases) { m in Text(m.rawValue).tag(m) }
                    }
                }
                Section("主题色") {
                    Picker("主题色", selection: $bPrefs.accentPreset) {
                        ForEach(AccentPreset.allCases) { p in Text(p.rawValue).tag(p) }
                    }
                }
                Section("iOS 27 液态玻璃与底栏") {
                    Toggle("悬浮底栏仅显示图标", isOn: $bPrefs.tabBarIconsOnly)
                    VStack(alignment: .leading) {
                        Text("玻璃模糊强度：\(Int(prefs.glassBlurRadius))")
                        Slider(value: $bPrefs.glassBlurRadius, in: 10...46)
                    }
                }
            }
            .navigationTitle("主题设置")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

struct PlaybackSettingsSheetView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                Section("音质偏好") {
                    Picker("Wi-Fi 期望音质", selection: $bPrefs.wifiQuality) {
                        ForEach(AudioQuality.allCases) { q in Text(q.displayName).tag(q) }
                    }
                    Picker("移动数据期望音质", selection: $bPrefs.cellularQuality) {
                        ForEach(AudioQuality.allCases) { q in Text(q.displayName).tag(q) }
                    }
                    Toggle("所选音质不可用时依次尝试更低音质", isOn: $bPrefs.allowQualityFallback)
                    Toggle("预加载下一首", isOn: $bPrefs.preloadNextTrack)
                }
                Section("音频焦点与外设") {
                    Toggle("与其他应用同时播放", isOn: $bPrefs.simultaneousPlayback)
                        .onChange(of: prefs.simultaneousPlayback) { _, _ in audio.configureAudioSession() }
                    Toggle("蓝牙耳机断连时自动暂停", isOn: $bPrefs.pauseOnBluetoothDisconnect)
                }
            }
            .navigationTitle("播放设置")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

struct LyricSettingsSheetView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                Section("多模态歌词与 AMLL") {
                    Toggle("显示歌词翻译", isOn: $bPrefs.showLyricTranslation)
                    Toggle("显示歌词罗马音", isOn: $bPrefs.showLyricRomanization)
                    Toggle("AMLL 景深模糊", isOn: $bPrefs.amllDepthBlurEnabled)
                    Toggle("AMLL 长音字重强调", isOn: $bPrefs.amllSustainedWeightEnabled)
                    Toggle("背景年轮扩散动效", isOn: $bPrefs.showAlbumRings)
                }
                Section("系统桌面与锁屏联动") {
                    Toggle("灵动岛与锁屏实时歌词", isOn: $bPrefs.dynamicIslandLyricsEnabled)
                    Toggle("画中画 (PiP) 悬浮歌词窗", isOn: $bPrefs.pipLyricsEnabled)
                        .onChange(of: prefs.pipLyricsEnabled) { _, on in
                            if on { PiPLyricsController.shared.start() }
                        }
                }
            }
            .navigationTitle("歌词设置")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}
