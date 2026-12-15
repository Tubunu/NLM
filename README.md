# NLmusic for iOS 26/27 (Liquid Glass)

基于 Swift 6 + SwiftUI 原生打造的 NLmusic iOS 客户端（面向个人自用 / 自签侧载 / 开源自编译），支持 **Windows 纯云端构建**。

## 核心模块
- **四大原版页面 + 搜索球**：`首页`（封面流、每日推荐、排行榜、热门歌单宫格/列表切换）、`刷歌`（全屏竖屏流与独立动效）、`我的`（唱片墙海报/壁纸导出、收藏、试听、本地/NAS、歌单管理）、`设置`（全链路参数与诊断）+ 独立搜索入口。
- **音源解析与扩展**：本地文件夹（Security-Scoped Bookmark）、Navidrome/OpenSubsonic、WebDAV，以及内置 `JavaScriptCore` LX UserApi v2 沙箱（强制 HTTPS 与 SSRF 内网阻断）。
- **AVAudioEngine DSP**：10 段参数均衡器（31Hz–16kHz + 预设）、空间声场、混响、vDSP 实时频谱分析、倍速不变调、蓝牙断连自动暂停。
- **多模态歌词与系统联动**：默认「封面」竖屏上下排、AMLL 逐字（景深虚化 + 长音强调）、黑胶唱片、巨幕、MiSide 掉落、星潮银河、跳一跳，支持灵动岛实时活动与画中画（PiP）悬浮歌词。
- **跨端兼容数据层**：复用 SQLite `playlists` / `songs` / `listening` 表结构，支持 `NLmusic JSON v3` 备份与检查点恢复，与 Android v3.4 互通。

## Windows 纯云端构建与安装指南
1. 在 Windows 上将 `NLmusic-iOS/` 推送至你的 GitHub 仓库（确保包含 `.github/workflows/build-ios.yml` 与 `project.yml`）。
2. GitHub Actions 将在 `macos-26` Runner 上自动安装 `xcodegen` 并生成无签名 `NLmusic-iOS-unsigned.ipa` Artifact。
3. 若 Runner 镜像暂未提供 `macos-26` 标签，可将 `.github/workflows/build-ios.yml` 中的 `runs-on` 临时改为 `macos-15`（代码中的 `#if compiler(>=6.2)` 会自动平滑回退）。
4. 下载 `.ipa` 后，使用 **SideStore**（推荐，支持 7 天自动续签与灵动岛扩展重签）、**AltStore** 或 **LiveContainer** 侧载到 iPhone。
