import SwiftUI
import UniformTypeIdentifiers

struct SourceSettingsView: View {
    @Environment(AppPreferences.self) private var prefs
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(\.dismiss) private var dismiss

    @State private var httpsScriptInput = ""
    @State private var showFileImporter = false
    @State private var showPasteSheet = false
    @State private var pastedRawText = ""
    @State private var alertMessage: String?
    @State private var pendingCompanionScriptID: String?
    @State private var pendingCompanionCount: Int = 0
    @State private var importBanner: (isError: Bool, text: String)?

    var body: some View {
        @Bindable var bPrefs = prefs
        NavigationStack {
            Form {
                if let importBanner {
                    Section {
                        HStack(spacing: 10) {
                            Image(systemName: importBanner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(importBanner.isError ? .red : .green)
                            Text(importBanner.text)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(importBanner.isError ? .red : .primary)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("音源运行逻辑（5 级解析瀑布流）") {
                    Picker("运行模式", selection: $bPrefs.sourceRunMode) {
                        ForEach(SourceRunMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Text("1. 本地/缓存 → 2. 优选缓存 → 3. NAS/WebDAV → 4. 主平台 LX → 5. 跨平台兜底")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("导入 JSON 音源包 / JS 脚本（免登录解析）") {
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("导入音源包 (.json / .js · 支持 lx-userapi-v2)", systemImage: "doc.badge.plus")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }

                    Button {
                        showPasteSheet = true
                    } label: {
                        Label("粘贴 JSON / JS 内容导入", systemImage: "doc.on.clipboard")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }

                    HStack {
                        TextField("输入 HTTPS .json 或 .js 链接", text: $httpsScriptInput)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                        Button("添加 HTTPS") {
                            Task {
                                do {
                                    let summary = try await sources.importHTTPScript(urlString: httpsScriptInput)
                                    httpsScriptInput = ""
                                    alertMessage = "已装载：\(summary.scriptName)（通道：\(summary.channels.joined(separator: "/"))）"
                                } catch {
                                    alertMessage = error.localizedDescription
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Section("已装载音源（LX UserApi v2 · JSC 沙箱）") {
                    ForEach(sources.scripts) { script in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(script.name).font(.system(size: 14, weight: .semibold))
                                    Text("\(script.kindLabel) · v\(script.version) · \(script.lastLatencyMs.map { "\($0) ms" } ?? "就绪") · \(script.statusText)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let desc = script.descriptionText, !desc.isEmpty {
                                        Text(desc)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { script.enabled },
                                    set: { _ in sources.toggleScript(id: script.id) }
                                ))
                                .labelsHidden()
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(script.platformStatuses) { p in
                                        Text("\(p.channel): \(p.message)")
                                            .font(.system(size: 10, weight: .bold))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(p.passed ? Color.green.opacity(0.16) : Color.secondary.opacity(0.15), in: Capsule())
                                    }
                                    if script.localScriptCode != nil {
                                        Button(sources.isProbing ? "测速中..." : "逐平台测速") {
                                            Task { await sources.testPerPlatformSpeed(scriptID: script.id) }
                                        }
                                        .font(.caption.bold())
                                        .disabled(sources.isProbing)
                                    }
                                    if script.removable {
                                        Button("删除", role: .destructive) {
                                            sources.removeScript(id: script.id)
                                        }
                                        .font(.caption.bold())
                                    }
                                }
                            }

                            if !script.bundleRemoteSources.isEmpty {
                                Button {
                                    Task {
                                        let res = await sources.importCompanionRemoteSources(from: script.id)
                                        alertMessage = "伴随在线音源装载完成：成功 \(res.succeeded) 个，失败 \(res.failed) 个"
                                    }
                                } label: {
                                    Label("一键装载 JSON 附带的 \(script.bundleRemoteSources.count) 个在线音源（VIP 跨源兜底）", systemImage: "square.and.arrow.down.on.square")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    Button("重建音源运行时") {
                        sources.rebuildRuntime()
                        alertMessage = "已释放并重建 JavaScriptCore 运行时"
                    }
                }

                Section("远端 HTTPS 音源清单（≤ 128 KiB）") {
                    TextField("HTTPS 清单 URL", text: $bPrefs.remoteManifestURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                    Button("更新音源清单") {
                        Task {
                            do {
                                let count = try await sources.updateRemoteManifest(urlString: prefs.remoteManifestURL)
                                alertMessage = "已更新清单，新增 \(count) 条音源"
                            } catch {
                                alertMessage = error.localizedDescription
                            }
                        }
                    }
                }

                Section("运行安全与解析策略") {
                    Toggle("第三方音源网络防护（禁止内网与 HTTP 降级）", isOn: $bPrefs.thirdPartyNetworkGuard)
                    Toggle("跨平台自动优选换源（主源无直链或试听时自动换源）", isOn: $bPrefs.autoFallbackSource)
                    Toggle("允许播放试听片段", isOn: $bPrefs.allowPreviewPlayback)
                }
            }
            .navigationTitle("音源设置与解析")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成") { dismiss() } } }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.json, .javaScript, .plainText, .data, .item]
            ) { res in
                switch res {
                case .success(let url):
                    importBanner = (false, "正在读取：\(url.lastPathComponent)...")
                    do {
                        let summary = try sources.importSourceFile(fileURL: url)
                        let typeText = summary.isJSONBundle ? "JSON 音源包" : "JS 脚本"
                        let chText = summary.channels.joined(separator: " / ")
                        importBanner = (false, "已导入 \(typeText)：\(summary.scriptName) (v\(summary.version)) · 通道：\(chText)")

                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(450))
                            if summary.companionRemoteSourcesCount > 0,
                               let matched = sources.externalLXScripts.first(where: { $0.name == summary.scriptName }) {
                                pendingCompanionScriptID = matched.id
                                pendingCompanionCount = summary.companionRemoteSourcesCount
                            } else {
                                alertMessage = "已导入 \(typeText)：\(summary.scriptName) (v\(summary.version))\n已激活通道：\(chText)"
                            }
                        }
                    } catch {
                        let msg = "导入失败：\(error.localizedDescription)"
                        importBanner = (true, msg)
                        RuntimeLog.shared.error("音源文件导入失败: \(error.localizedDescription)")
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(450))
                            alertMessage = msg
                        }
                    }
                case .failure(let error):
                    let msg = "文件选择器返回失败：\(error.localizedDescription)"
                    importBanner = (true, msg)
                    RuntimeLog.shared.error(msg)
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(450))
                        alertMessage = msg
                    }
                }
            }
            .confirmationDialog(
                "检测到 JSON 附带 \(pendingCompanionCount) 个在线备用音源",
                isPresented: Binding(get: { pendingCompanionScriptID != nil }, set: { if !$0 { pendingCompanionScriptID = nil } }),
                titleVisibility: .visible
            ) {
                Button("同时装载伴随在线音源（推荐，VIP 跨源兜底）") {
                    guard let sid = pendingCompanionScriptID else { return }
                    pendingCompanionScriptID = nil
                    Task {
                        let res = await sources.importCompanionRemoteSources(from: sid)
                        alertMessage = "已装载主音源并完成伴随音源加载：新增 \(res.succeeded) 个在线音源（失败 \(res.failed) 个），现在可直接搜索并免登录播歌。"
                    }
                }
                Button("仅使用直连解析", role: .cancel) {
                    pendingCompanionScriptID = nil
                    alertMessage = "主音源包已装载，后续可随时在列表下方补充装载伴随在线音源。"
                }
            } message: {
                Text("同时装载伴随在线音源后，当单平台直连需要会员时会自动跨平台兜底换源。")
            }
            .sheet(isPresented: $showPasteSheet) {
                NavigationStack {
                    VStack(spacing: 12) {
                        Text("粘贴 lx-userapi-v2 JSON 音源包或 UserApi v2 JS 源码")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        TextEditor(text: $pastedRawText)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(8)
                            .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding()
                    .navigationTitle("粘贴导入音源")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("取消") { showPasteSheet = false }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("导入") {
                                guard let data = pastedRawText.data(using: .utf8) else { return }
                                do {
                                    let summary = try sources.importSourceData(data, fallbackName: "粘贴导入音源")
                                    let chText = summary.channels.joined(separator: " / ")
                                    pastedRawText = ""
                                    showPasteSheet = false
                                    importBanner = (false, "已粘贴导入：\(summary.scriptName) · 通道：\(chText)")
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(400))
                                        if summary.companionRemoteSourcesCount > 0,
                                           let matched = sources.externalLXScripts.first(where: { $0.name == summary.scriptName }) {
                                            pendingCompanionScriptID = matched.id
                                            pendingCompanionCount = summary.companionRemoteSourcesCount
                                        } else {
                                            alertMessage = "已导入：\(summary.scriptName)\n已激活通道：\(chText)"
                                        }
                                    }
                                } catch {
                                    importBanner = (true, error.localizedDescription)
                                    alertMessage = error.localizedDescription
                                }
                            }
                            .bold()
                            .disabled(pastedRawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
            .alert("音源提示", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }
}

struct SourceSwitchResolverSheet: View {
    @Environment(AudioPlaybackCoordinator.self) private var audio
    @Environment(SourceOrchestrator.self) private var sources
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("实时音源解析追踪 · \(audio.currentTrack.title)") {
                    if sources.lastAttempts.isEmpty {
                        Text("尚未触发网络音源解析，点击下方“重新解析并测速”查看结果")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(sources.lastAttempts) { attempt in
                            HStack {
                                Image(systemName: attempt.passed ? "checkmark.circle.fill" : "xmark.circle")
                                    .foregroundStyle(attempt.passed ? .green : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(attempt.stage) · \(attempt.providerName)").font(.subheadline.bold())
                                    Text("\(attempt.detail) (\(attempt.latencyMs) ms)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    Button("重新解析并测速") {
                        Task {
                            _ = await sources.resolvePlayableStream(for: audio.currentTrack, expectedQuality: AppPreferences.shared.wifiQuality)
                        }
                    }
                }

                Section("可用音源通道（点击登记跨平台优选）") {
                    ForEach(sources.scripts.filter(\.enabled)) { script in
                        Button {
                            var updated = audio.currentTrack
                            updated.sourceID = script.id
                            updated.sourceLabel = script.name
                            Task {
                                await LibraryDatabase.shared.savePreferredSource(
                                    PreferredSourceEntry(
                                        originalKey: audio.currentTrack.songKey,
                                        preferredSourceID: script.id,
                                        preferredTrack: updated,
                                        updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
                                    )
                                )
                            }
                            audio.playTrack(updated)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(script.name).foregroundStyle(.primary)
                                    Text("\(script.kindLabel) · \(script.lastLatencyMs.map { "\($0) ms" } ?? "就绪")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if audio.currentTrack.sourceID == script.id {
                                    Text("当前优选").font(.caption.bold()).foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("音源解析与换源优选")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
        }
    }
}
