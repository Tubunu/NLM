import SwiftUI

struct SettingsView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(SourceOrchestrator.self) private var sources

    let onOpenSources: () -> Void

    @State private var showAccountSheet = false
    @State private var showThemeSheet = false
    @State private var showDisplayCompatSheet = false
    @State private var showPlaybackSheet = false
    @State private var showLyricSheet = false
    @State private var showSearchSetSheet = false
    @State private var showStatsSheet = false
    @State private var showBackupSheet = false
    @State private var showStorageSheet = false
    @State private var showNetworkSheet = false
    @State private var showDownloadSheet = false
    @State private var showLogSheet = false

    var body: some View {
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
                    navRow(title: "主题设置", sub: "iOS 27 液态玻璃 · 封面取色 · 背景样式", icon: "sun.max.fill", color: .purple) { showThemeSheet = true }
                    navRow(title: "显示与兼容性", sub: "UI 缩放 · 装饰动画 · 120Hz 帧率 HUD · 安全模式", icon: "display", color: .indigo) { showDisplayCompatSheet = true }
                }

                sectionLabel("播放、歌词与搜索")
                NLInsetGroup {
                    navRow(title: "播放设置", sub: "Wi-Fi/蜂窝期望音质 · 卡顿重解析 · 进度记忆", icon: "play.fill", color: .red) { showPlaybackSheet = true }
                    navRow(title: "歌词设置", sub: "AMLL 景深长音光罩 · 黑胶调节 · 灵动岛 · PiP", icon: "quote.bubble", color: .pink) { showLyricSheet = true }
                    navRow(title: "搜索设置", sub: "搜索历史 · 热门词 · 跨平台结果去重", icon: "magnifyingglass", color: .teal) { showSearchSetSheet = true }
                }

                sectionLabel("数据与软件")
                NLInsetGroup {
                    navRow(title: "听歌统计", sub: "16 周热力图 · 连续天数 · 24 小时与 Top 20", icon: "chart.bar.xaxis", color: .orange) { showStatsSheet = true }
                    navRow(title: "备份管理", sub: "兼容 Android v3.4 JSON 备份与检查点恢复", icon: "externaldrive.badge.icloud", color: .cyan) { showBackupSheet = true }
                    navRow(title: "存储空间管理", sub: "离线音频与缓存分类清理", icon: "internaldrive", color: .mint) { showStorageSheet = true }
                    navRow(title: "网络用量统计", sub: "Wi-Fi / 蜂窝移动流量明细", icon: "antenna.radiowaves.left.and.right", color: .blue) { showNetworkSheet = true }
                    navRow(title: "下载设置与任务", sub: "文件命名模板 · 批量离线 · 进度管理", icon: "arrow.down.circle.fill", color: .blue) { showDownloadSheet = true }
                    navRow(title: "关于软件与运行日志", sub: "NLmusic 3.4 (7) · 脱敏运行日志导出", icon: "info.circle", color: .gray) { showLogSheet = true }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 150)
        }
        .sheet(isPresented: $showAccountSheet) { AccountServerSheetView() }
        .sheet(isPresented: $showThemeSheet) { ThemeSettingsSheetView() }
        .sheet(isPresented: $showDisplayCompatSheet) { DisplayCompatibilitySheetView() }
        .sheet(isPresented: $showPlaybackSheet) { PlaybackSettingsSheetView() }
        .sheet(isPresented: $showLyricSheet) { LyricSettingsSheetView() }
        .sheet(isPresented: $showSearchSetSheet) { SearchSettingsSheetView() }
        .sheet(isPresented: $showStatsSheet) { ListeningStatsSheetView() }
        .sheet(isPresented: $showBackupSheet) { BackupRestoreSheetView() }
        .sheet(isPresented: $showStorageSheet) { StorageCleanupSheetView() }
        .sheet(isPresented: $showNetworkSheet) { NetworkUsageSheetView() }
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
            Text("纯原生 Swift 6 + SwiftUI Liquid Glass 架构，完整支持多平台榜单、LX v2 JSON 音源导入与跨端备份互通。")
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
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
                Section("主题色（支持实时封面取色）") {
                    Picker("主题色", selection: $bPrefs.accentPreset) {
                        ForEach(AccentPreset.allCases) { p in Text(p.rawValue).tag(p) }
                    }
                }
                Section("播放页背景样式") {
                    Picker("背景动效风格", selection: $bPrefs.playerBackgroundStyle) {
                        ForEach(PlayerBackgroundStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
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

struct DisplayCompatibilitySheetView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                Section("画面与性能") {
                    VStack(alignment: .leading) {
                        Text("界面缩放比例：\(Int(prefs.uiScalePercent))%")
                        Slider(value: $bPrefs.uiScalePercent, in: 85...115, step: 5)
                    }
                    Toggle("装饰性流体与粒子动画", isOn: $bPrefs.decorativeAnimationsEnabled)
                    Toggle("实时帧率与内存调试浮窗 (120Hz)", isOn: $bPrefs.showFPSHud)
                }
                Section("启动安全保护") {
                    Button("解除安全启动保护锁") {
                        RuntimeLog.shared.resetSafeBootLock()
                    }
                    Text("若连续两次启动崩溃将自动降级动效并保留所有歌单与音源数据。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("显示与兼容性")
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
                Section("网络分流音质（当前：\(audio.isOnCellularNetwork ? "蜂窝数据" : "Wi-Fi / 无限制")）") {
                    Picker("Wi-Fi 期望音质", selection: $bPrefs.wifiQuality) {
                        ForEach(AudioQuality.allCases) { q in Text(q.displayName).tag(q) }
                    }
                    Picker("移动数据期望音质", selection: $bPrefs.cellularQuality) {
                        ForEach(AudioQuality.allCases) { q in Text(q.displayName).tag(q) }
                    }
                    Toggle("所选音质不可用时依次尝试更低音质", isOn: $bPrefs.allowQualityFallback)
                    Toggle("预加载下一首直链", isOn: $bPrefs.preloadNextTrack)
                    Toggle("缓冲超 25 秒自动重解析新链接", isOn: $bPrefs.autoRecoverStall25s)
                }
                Section("播放行为与外设") {
                    Toggle("记住上次播放队列与进度", isOn: $bPrefs.rememberPlaybackProgress)
                    Toggle("播放页屏幕常亮", isOn: $bPrefs.keepScreenAwakeInPlayer)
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
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                Section("基础排版与同步") {
                    Toggle("显示歌词翻译", isOn: $bPrefs.showLyricTranslation)
                    Toggle("显示歌词罗马音", isOn: $bPrefs.showLyricRomanization)
                    VStack(alignment: .leading) {
                        Text("歌词字号：\(Int(prefs.lyricFontSize)) pt")
                        Slider(value: $bPrefs.lyricFontSize, in: 18...34, step: 1)
                    }
                    Stepper("时间偏移：\(prefs.lyricOffsetMs) ms", value: $bPrefs.lyricOffsetMs, in: -10_000...10_000, step: 500)
                    Button("重新检索当前曲目歌词") {
                        Task { await audio.refreshLyrics() }
                    }
                }
                Section("AMLL 逐字动效") {
                    Toggle("AMLL 景深模糊（拖拽时自动取消）", isOn: $bPrefs.amllDepthBlurEnabled)
                    Toggle("AMLL 长音字重强调", isOn: $bPrefs.amllSustainedWeightEnabled)
                    Toggle("正在唱的字柔光强调", isOn: $bPrefs.amllWordGlowEnabled)
                    Toggle("背景年轮扩散动效", isOn: $bPrefs.showAlbumRings)
                }
                Section("黑胶、掉落与银河参数") {
                    Toggle("黑胶机械唱臂显示", isOn: $bPrefs.vinylTonearmEnabled)
                    Toggle("黑胶唱片光泽反光", isOn: $bPrefs.vinylGlossEnabled)
                    VStack(alignment: .leading) {
                        Text("黑胶唱片大小：\(Int(prefs.vinylDiscScale * 100))%")
                        Slider(value: $bPrefs.vinylDiscScale, in: 0.75...1.25, step: 0.05)
                    }
                    Picker("MiSide 掉落方式", selection: $bPrefs.dropLyricStyle) {
                        ForEach(DropLyricStyle.allCases) { st in Text(st.rawValue).tag(st) }
                    }
                    Stepper("星潮粒子数量：\(prefs.starParticleCount)", value: $bPrefs.starParticleCount, in: 16...120, step: 8)
                }
                Section("系统桌面、刷歌与车载联动") {
                    Toggle("灵动岛与锁屏实时歌词", isOn: $bPrefs.dynamicIslandLyricsEnabled)
                    Toggle("画中画 (PiP) 悬浮歌词窗", isOn: $bPrefs.pipLyricsEnabled)
                        .onChange(of: prefs.pipLyricsEnabled) { _, on in
                            if on { PiPLyricsController.shared.start() }
                        }
                    Toggle("蓝牙 / 车载曲名输出实时歌词", isOn: $bPrefs.bluetoothFullLyrics)
                }
            }
            .navigationTitle("歌词设置")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

struct SearchSettingsSheetView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                Section("搜索体验") {
                    Toggle("保存本地搜索历史", isOn: $bPrefs.saveSearchHistory)
                    Toggle("显示热门搜索推荐词", isOn: $bPrefs.showHotSearch)
                    Toggle("搜索结果跨平台自动去重", isOn: $bPrefs.deduplicateSearchResults)
                }
                Section("历史管理") {
                    Button("清空全部搜索历史 (\(prefs.searchHistory.count))", role: .destructive) {
                        prefs.clearSearchHistory()
                    }
                    .disabled(prefs.searchHistory.isEmpty)
                }
            }
            .navigationTitle("搜索设置")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}

struct NetworkUsageSheetView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("当前网络状态") {
                    LabeledContent("连接类型", value: audio.isOnCellularNetwork ? "蜂窝移动网络" : "Wi-Fi / 有线网络")
                    LabeledContent("当前自动选择音质", value: audio.expectedNetworkQuality.displayName)
                }
                Section("累计应用统计流量") {
                    LabeledContent("Wi-Fi 已记录下载", value: ByteCountFormatter.string(fromByteCount: prefs.wifiBytesUsed, countStyle: .file))
                    LabeledContent("蜂窝移动已记录流量", value: ByteCountFormatter.string(fromByteCount: prefs.cellularBytesUsed, countStyle: .file))
                }
                Button("重置流量统计", role: .destructive) {
                    prefs.resetNetworkStats()
                }
            }
            .navigationTitle("网络用量统计")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
        }
    }
}
