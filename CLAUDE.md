# CLAUDE.md

本文件为 AI 编码助手在本仓库（LanDrop）中开发、调试、测试与打包提供架构说明与硬性约束。

## 项目概览

LanDrop 是基于 **Flutter (Dart)** 的跨平台局域网文件传输工具，包含两个独立 Flutter 工程：

- `desktop/`：跨平台桌面端，支持 **macOS / Windows / Linux**（`pubspec.yaml`：`landrop_desktop`，`v2.0.0+1`）。
- `mobile/`：移动端，支持 **iOS / Android**（`pubspec.yaml`：`landrop_mobile`，`v1.0.0+1`）。

两端共享完全一致的线协议（`lan-drop/1` + `ldx/1`）与 Liquid Glass 液态玻璃视觉体系，且保持与旧版 `lan-drop/1` 设备的向后兼容。

## 常用命令

```bash
# 桌面端检查与测试
cd desktop && flutter pub get && flutter analyze && flutter test

# 移动端检查与测试
cd mobile && flutter pub get && flutter analyze && flutter test

# 本地打包（统一输出至 ./dist/）
./scripts/package_macos.sh                 # macOS DMG + Android APK + iOS IPA
./scripts/package_macos.sh --skip-build    # 直接复用最新 Release 产物打包
# Windows: powershell -ExecutionPolicy Bypass -File .\scripts\package_windows.ps1
# Linux:   ./scripts/package_linux.sh
```

> 若 macOS 本机使用 Ruby 2.6 运行 CocoaPods 打包，需带 `export RUBYOPT="-rlogger"`。

## 目录架构

### `desktop/lib/`
- `core/protocol/`：`discovery_service.dart`（UDP 45671 + `/24` 探测）、`transfer_server.dart`（HTTP 45672）、`transfer_client.dart`、`ldx_frame.dart` / `ldx_part_store.dart` / `ldx_server.dart` / `ldx_client.dart`（TCP 45673 二进制帧断点续传）、`path_expander.dart`（多级文件夹递归展开）、`path_safety.dart`。
- `core/desktop/`：`desktop_integration.dart`（`window_manager` 标题栏/深浅色同步、`tray_manager` 系统托盘、`hotkey_manager` 全局快捷键截图、`pasteboard` 剪贴板读写、`launch_at_startup` 开机自启、`desktop_drop` 拖拽）。
- `core/storage/`：`desktop_storage.dart`；`core/models/models.dart`；`core/constants.dart`。
- `state/`：`desktop_controller.dart`（设备列表、本机虚拟设备 `__local__`、并发队列控制 1–32、自动接收、历史与设置持久化）。
- `ui/`：`app_theme.dart`、`sidebar_panel.dart`、`send_workspace.dart`、`queue_workspace.dart`、`history_workspace.dart`、`settings_dialog.dart`、`text_input_dialog.dart`。

### `mobile/lib/`
- `core/protocol/`：与 `desktop/lib/core/protocol/` 保持字节级一致的发现、HTTP 与 LDX/1 实现。
- `core/storage/`：`app_storage.dart`（针对 iOS 重装后沙盒容器 UUID 变化，历史记录采用相对路径存储 + 旧绝对路径自愈，发送媒体持久化至 `<saveDir>/.history-media/`）。
- `state/`：`landrop_controller.dart`。
- `ui/`：`app_theme.dart`、`home_screen.dart`、`history_screen.dart`（`PageView` 左右滑动切 Tab、列表/网格切换、批量删除、全屏缩放预览、转发）、`settings_screen.dart`、`text_input_dialog.dart`。

## 协议兼容性红线（不可破坏）

1. **协议标识固定**：`PROTOCOL = 'lan-drop/1'` 不可修改，所有 UDP/HTTP 报文必须携带并校验该字段。
2. **端口策略**：
   - UDP 发现端口：`45671`
   - HTTP 传输端口：优先 `45672`，占用时回退临时端口，实际端口通过广播包和 `/whoami` 告知对端，**禁止硬编码目标端口为 45672**。
   - LDX/1 TCP 端口：优先 `45673`，由 `/whoami` 的 `capabilities`（含 `ldx-stream-v1`）与 `ldxPort` 协商启用。
3. **LDX/1 断点续传校验**：12 字节固定帧头；续传衔接窗口必须严格保持 **64 KiB SHA-256 hex (`overlapDigest`)**，不可随意修改窗口大小或哈希算法。
4. **接收端防覆盖与原子落盘**：传输中写入临时 `.landrop-part` 文件，完成后原子重命名；同名文件追加 ` (1)`、` (2)` 避免覆盖；路径段必须经过安全校验防止路径穿越。
5. **去重与幂等**：`/message` 按 `senderId:messageId` 去重；新增服务端幂等能力时，必须通过 `/whoami` 的 `capabilities` 字段协商，不可假设旧客户端已支持。

## UI 与渲染性能规范

1. **禁止高开销每帧重绘**：
   - `LiquidBackground` 保持静态 `RepaintBoundary` 极光光晕层，禁止加回每帧 60/120fps 的 `AnimationController.repeat()` 全屏重绘。
   - `LiquidGlass` 默认 `useBlur: false`，通过镜面高光渐变 + 双层描边 + 外层阴影呈现玻璃质感，避免单页大量 `BackdropFilter` 触发 GPU `saveLayer` 离屏模糊卡顿（仅底部导航栏等极少量悬浮层可按需开启轻量模糊）。
2. **动画时长收敛**：切 Tab、主题切换与点击反馈保持短促流畅（`80ms–200ms`，`Curves.easeOutCubic`）。
3. **macOS 标题栏一体化**：桌面端使用 `TitleBarStyle.hidden` + `windowButtonVisibility: true` + `DragToMoveArea`，并在主题切换时调用 `syncWindowBrightness` 同步原生窗口外观。

## 平台与构建注意事项

- **Android 构建**：`mobile/android/build.gradle.kts` 中已处理第三方插件 `compileSdk` 对齐（36）以及 JDK 17 下 AGP Release Lint 的兼容配置，修改 Gradle 配置时注意保留。
- **Flutter 3.50+ 静态分析**：`desktop/analysis_options.yaml` 与 `mobile/analysis_options.yaml` 已配置忽略 `deprecated_member_use` 信息级提示，保持 `flutter analyze` 为 `0 issues`。
- **代码与文案约定**：UI 文案、错误提示与代码注释统一使用**简体中文**（专有名词与标识符除外）。
- **打包边界**：Flutter 桌面端不支持跨操作系统交叉编译；Windows 与 Linux 包通过 `.github/workflows/build-all.yml` 或在对应操作系统运行 `scripts/` 下的脚本构建。
- **版本号约定**：小版本修复不升级版本号；自下一次正式发版起，`desktop/pubspec.yaml` 与 `mobile/pubspec.yaml` 保持相同主版本号对齐（例如统一升级至 `2.1.0+1`）。
