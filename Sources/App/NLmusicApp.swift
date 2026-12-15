import SwiftUI

@main
struct NLmusicApp: App {
    @State private var prefs = AppPreferences.shared
    @State private var audio = AudioPlaybackCoordinator.shared
    @State private var sources = SourceOrchestrator.shared
    @State private var downloads = DownloadManager.shared
    @State private var isSafeBootMode = RuntimeLog.shared.beginStartupWatchdog()
    @State private var urlImportAlert: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if isSafeBootMode {
                    SafeBootRecoveryView(onContinue: {
                        RuntimeLog.shared.resetSafeBootLock()
                        isSafeBootMode = false
                    })
                } else {
                    RootShellView()
                        .environment(prefs)
                        .environment(audio)
                        .environment(sources)
                        .environment(downloads)
                        .preferredColorScheme(NLThemePalette.colorScheme(for: prefs.themeMode))
                        .tint(NLThemePalette.accentColor(for: prefs.accentPreset, dynamicCoverColor: audio.dynamicCoverColor))
                        .dynamicTypeSize(mappedDynamicTypeSize(prefs.uiScalePercent))
                        .onOpenURL { url in
                            guard url.isFileURL else { return }
                            let ext = url.pathExtension.lowercased()
                            guard ext == "json" || ext == "js" else { return }
                            do {
                                let summary = try sources.importSourceFile(fileURL: url)
                                let chText = summary.channels.joined(separator: " / ")
                                RuntimeLog.shared.info("onOpenURL 导入音源成功: \(summary.scriptName) (\(chText))")
                                urlImportAlert = "已从外部文件导入音源：\(summary.scriptName) (v\(summary.version))\n支持通道：\(chText)"
                            } catch {
                                RuntimeLog.shared.error("onOpenURL 导入音源失败: \(error.localizedDescription)")
                                urlImportAlert = "外部音源导入失败：\(error.localizedDescription)"
                            }
                        }
                        .alert("音源导入", isPresented: Binding(get: { urlImportAlert != nil }, set: { if !$0 { urlImportAlert = nil } })) {
                            Button("确定", role: .cancel) {}
                        } message: {
                            Text(urlImportAlert ?? "")
                        }
                        .task {
                            try? await Task.sleep(for: .seconds(2))
                            RuntimeLog.shared.markStartupHealthy()
                        }
                }
            }
        }
    }

    private func mappedDynamicTypeSize(_ percent: Double) -> DynamicTypeSize {
        if percent <= 90 { return .small }
        if percent < 105 { return .large }
        if percent < 112 { return .xLarge }
        return .xxLarge
    }
}

struct SafeBootRecoveryView: View {
    let onContinue: () -> Void
    @State private var showLogShare = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.orange)
                Text("NLmusic · 安全启动")
                    .font(.title2.bold())
                Text("检测到连续启动中断。已暂停高负载装饰动效；你的歌单、收藏和音源配置未被清除。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                Button("解除安全保护并继续") {
                    onContinue()
                }
                .buttonStyle(.borderedProminent)

                ShareLink(item: RuntimeLog.shared.snapshotText()) {
                    Label("导出运行日志 (TXT)", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
    }
}
