# LanDrop Mobile（iOS & Android · Flutter）

基于 Flutter 开发的 LanDrop 移动端客户端，与 `../desktop`（Electron 桌面端）实现**协议级双向互通**：

- **设备发现**：UDP `45671` 广播（`lan-drop/1`）+ `/24` 子网 HTTP `/whoami` 主动探测 + 手动输入 IP。
- **文本消息**：控制面 `POST /message` 即时收发（含 `messageId` 去重）。
- **文件传输**：
  - 优先协商 **`ldx/1`（TCP 45673）** 长连接二进制帧协议：支持 64 KiB SHA-256 衔接校验、断点续传、带内暂停 / 继续 / 取消。
  - 自动兼容旧版桌面端的 **HTTP `POST /offer` + `POST /upload`** 路径。
- **移动端特性**：传输中防息屏（`wakelock_plus`）、相册多选发送、本地文件多选发送、分类历史与系统分享导出。

---

## 本机环境状态与快速运行

- 本机已安装 **Flutter 3.50.2 (arm64)** 至 `~/development/flutter`，且 `android/`、`ios/` 原生工程壳与权限配置均已完成生成和合并。
- 运行静态检查与单元测试（含桌面端跨进程双向协议互通测试）：
  ```bash
  cd /Users/timon/github/landrop/mobile
  ~/development/flutter/bin/flutter analyze
  ~/development/flutter/bin/flutter test
  ```
- 如需在 iOS / Android 真机或模拟器上构建运行，仍需先在 macOS 上安装对应平台工具链：
  - **iOS**：从 App Store 安装 Xcode，执行 `sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer && sudo xcodebuild -runFirstLaunch && sudo gem install cocoapods`。
  - **Android**：安装 Android Studio 并配置 Android SDK，然后执行 `~/development/flutter/bin/flutter doctor --android-licenses`。
- 安装平台工具链后直接运行：
  ```bash
  cd /Users/timon/github/landrop/mobile
  ~/development/flutter/bin/flutter run
  ```

> **iOS 真机说明**：Apple 要求接收 UDP 广播（`255.255.255.255`）的 App 申请 `com.apple.developer.networking.multicast` Entitlement。未申请该权限时，本客户端仍会自动通过**同网段 `/whoami` 扫描**和**手动输入 IP**与桌面端正常互通。
