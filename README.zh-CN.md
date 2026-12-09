# LanDrop — 跨平台局域网高速文件传输工具

[English](README.md) | **简体中文**

基于 **Flutter** 构建的全平台局域网传输应用，支持 **macOS / Windows / Linux** 桌面端与 **iOS / Android** 移动端零配置互通。  
同一局域网内自动发现设备，支持文件、多级文件夹、截图/图片与文本极速传输，具备 **LDX/1 二进制流式断点续传** 与统一的 **Liquid Glass 液态玻璃** 深浅色界面。

## 核心特性

- **全平台互通**：macOS、Windows、Linux、iOS、Android 共享同一套 `lan-drop/1` + `ldx/1` 传输协议，无需登录与公网中转。
- **自动发现 + 兜底连接**：UDP `45671` 局域网广播 + 同网段 `/24` 主动探测 + 手动 IP 直连，应对屏蔽广播的企业/校园网络。
- **LDX/1 高速断点续传**：TCP `45673` 二进制帧传输，支持 64 KiB SHA-256 衔接校验、带内暂停/继续/取消、实时速度与剩余时间（ETA）统计。
- **多级文件夹与批量发送**：桌面端支持拖拽文件/文件夹与递归目录结构还原；支持配置最大并发传输数（1–32）。
- **图片、截图与文本**：
  - 桌面端支持全局快捷键区域截图、剪贴板图片粘贴（`Cmd/Ctrl+V`）与拖拽发送。
  - 移动端支持图片网格预览、全屏双指缩放查看、列表/网格视图切换与全品类一键转发。
- **接收管理与历史**：支持接收前弹窗确认或开启「自动接收」、分类历史（图片 / 文件 / 文本）查看、单条及批量删除（可选同步删除本地文件）。
- **跨平台桌面集成与多语言**：系统托盘常驻、关闭隐藏后台、开机自启、macOS 一体化隐藏标题栏、深浅色主题切换，以及 **简体中文 / 繁體中文 / English** 实时语言切换。

## 界面预览与 UI 设计文档

两端采用统一的 **Liquid Glass 液态玻璃** 视觉体系，支持浅色 / 深色 / 跟随系统模式切换：

### 桌面端（macOS / Windows / Linux）
遵循 Apple macOS Sequoia 原生通顶双栏 Split View 与全窗口单一分段铁律，详见 [桌面端全套四页高保真 UI 设计文档（V6）](docs/ui/desktop-ui-design.md)。

| 发送页（浅色模式） | 历史记录页（深色 · Photos 风格） |
| --- | --- |
| ![LanDrop 桌面端发送页](docs/ui/images/desktop-v6-send.jpg) | ![LanDrop 桌面端历史深色页](docs/ui/images/desktop-v6-history-dark.jpg) |
| **传输队列页** | **独立设置页** |
| ![LanDrop 桌面端传输队列页](docs/ui/images/desktop-v6-queue.jpg) | ![LanDrop 桌面端独立设置页](docs/ui/images/desktop-v6-settings.jpg) |

### 移动端（iOS / Android）
详细设计说明见 [移动端高保真 UI 设计文档](docs/ui/mobile-ui-design.md)。

![LanDrop 移动端高保真 UI 设计稿](docs/ui/images/mobile-ui-mockup.jpg)

## 仓库结构

```text
LanDrop/
├── desktop/                 # Flutter 桌面端（macOS / Windows / Linux）
│   ├── lib/
│   │   ├── core/            # 协议层（protocol/）、模型（models/）、存储（storage/）、桌面集成（desktop/）
│   │   ├── l10n/            # 多语言本地化（简体中文 / 繁體中文 / English）
│   │   ├── state/           # DesktopController 状态管理与并发调度
│   │   └── ui/              # Liquid Glass 主题与主工作台界面
│   └── test/                # 桌面端单元测试（含目录展开与 LDX 环回测试）
├── mobile/                  # Flutter 移动端（iOS / Android）
│   ├── lib/
│   │   ├── core/            # 与桌面端字节级一致的协议层（protocol/）、模型（models/）与沙盒自愈存储（storage/）
│   │   ├── l10n/            # 多语言本地化（简体中文 / 繁體中文 / English）
│   │   ├── state/           # LanDropController 移动端状态管理
│   │   └── ui/              # 发现、发送、历史与设置界面
│   └── test/                # 移动端协议与状态单元测试
├── docs/
│   └── ui/                  # 桌面端与移动端高保真 UI 设计文档及视觉效果图
├── scripts/                 # 各操作系统一键打包脚本（统一输出至 ./dist/）
│   ├── package_macos.sh     # macOS (.dmg) + Android (.apk) + iOS (.ipa)
│   ├── package_windows.ps1  # Windows (.zip)
│   └── package_linux.sh     # Linux (.tar.gz)
└── .github/workflows/
    └── build-all.yml        # GitHub Actions 多平台自动编译与打包
```

## 快速开发与测试

前置依赖：Flutter SDK `>= 3.24`（Dart `>= 3.4`）。

### 桌面端 (`desktop/`)

```bash
cd desktop
flutter pub get
flutter analyze
flutter test

# 按当前操作系统运行
flutter run -d macos
flutter run -d windows
flutter run -d linux
```

### 移动端 (`mobile/`)

```bash
cd mobile
flutter pub get
flutter analyze
flutter test

# 真机或模拟器运行
flutter run
```

## 多平台打包

所有本地打包脚本均统一将安装包输出至项目根目录 `./dist/`。

| 目标平台 | 本地打包命令 | 产物 |
| --- | --- | --- |
| macOS / Android / iOS | `./scripts/package_macos.sh`（复用最新构建可加 `--skip-build`） | `dist/LanDrop-*-macOS.dmg`<br>`dist/LanDrop-*-Android.apk`<br>`dist/LanDrop-*-iOS-dev.ipa` |
| Windows (x64) | `powershell -ExecutionPolicy Bypass -File .\scripts\package_windows.ps1` | `dist/LanDrop-*-Windows-x64.zip` |
| Linux (x64/arm64) | `./scripts/package_linux.sh` | `dist/LanDrop-*-Linux-*.tar.gz` |

> **云端全平台自动打包**：推送 `v*` 标签或在 GitHub 仓库的 **Actions → Build All Platforms** 点击 **Run workflow**，即可在云端并行编译并发布 macOS（`.dmg`）、Windows（`.zip`）、Linux（`.tar.gz`）、Android（`.apk`）以及未签名 iOS（`.ipa`，支持 AltStore / SideStore / Sideloadly 自签安装）五端测试包。

## 传输协议概览

```text
┌── 发送端 ──┐                                  ┌── 接收端 ──┐
│ Discovery  │── UDP 45671 广播 / /24 探测 ────▶│ Discovery  │
│ HTTP       │── GET /whoami (能力协商) ───────▶│ HTTP 45672 │
│ LDX/1      │── TCP 45673 二进制帧断点续传 ───▶│ LDX  45673 │
│ (兜底HTTP) │── POST /offer + /upload ────────▶│ HTTP 45672 │
└────────────┘                                  └────────────┘
```

- **能力分流**：发送前先请求 `/whoami`，若对端声明 `ldx-stream-v1` 且携带 `ldxPort`，优先走 TCP `45673`（`ldx/1`）断点续传通道；否则自动回退至 HTTP `/offer` + `/upload`。
- **文本消息**：通过 `POST /message` 即时投递，接收端按 `senderId:messageId` 自动去重。

## 使用注意

- **仅限可信局域网**：当前传输为局域网直连明文，不经由公网服务器。
- **防火墙放行**：首次运行请允许系统防火墙放行 UDP `45671` 与 TCP `45672` / `45673`（Windows 建议同时勾选专用与公用网络）。
- **macOS 本地网络权限**：macOS 15+ 安装版首次使用需在「系统设置 → 隐私与安全性 → 本地网络」中允许 LanDrop。
- **Linux 依赖**：编译或运行 Linux 桌面端需安装 `libgtk-3-dev`、`libayatana-appindicator3-dev`、`libkeybinder-3.0-dev`（运行期对应动态库）。
