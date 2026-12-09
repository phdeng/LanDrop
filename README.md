# LanDrop — Cross-Platform LAN File Transfer

**English** | [简体中文](README.zh-CN.md)

A cross-platform local-network file transfer utility built with **Flutter**, supporting seamless peer-to-peer transfers across **macOS, Windows, Linux, iOS, and Android**.  
Automatically discovers nearby devices on the same LAN and transfers files, nested folders, screenshots/images, and text at high speed with **LDX/1 binary resumable streaming** and a unified **Liquid Glass** light/dark UI.

## Key Features

- **Cross-Platform Interoperability**: macOS, Windows, Linux, iOS, and Android share the exact same `lan-drop/1` + `ldx/1` wire protocol — no accounts, no cloud relay.
- **Auto Discovery + Manual Fallback**: UDP `45671` LAN broadcast + `/24` active subnet sweep + manual IP connection for broadcast-restricted networks.
- **LDX/1 High-Speed Resumable Transfer**: TCP `45673` binary framing with 64 KiB SHA-256 overlap verification, in-band pause/resume/cancel, real-time transfer speed, and ETA.
- **Nested Folders & Batch Queue**: Desktop supports drag-and-drop files/folders with full directory structure preservation and configurable max concurrent transfers (1–32).
- **Images, Screenshots & Text**:
  - Desktop: Global hotkey region capture, clipboard image paste (`Cmd/Ctrl+V`), and drag-and-drop preview.
  - Mobile: Thumbnail grid preview, full-screen pinch-to-zoom viewer, list/grid view switching, and one-tap forwarding across all content types.
- **Receive Control & History**: Interactive confirmation or optional **Auto-Accept**, categorized history (Images / Files / Text), single & batch deletion (with optional local file removal).
- **Native Desktop Integration & Multilingual UI**: System tray residency, close-to-tray, launch at startup, integrated macOS titlebar, Light/Dark/System themes, and real-time language switching (**简体中文 / 繁體中文 / English**).

## UI Preview & Design Specs

Both desktop and mobile share a unified **Liquid Glass** design language with Light / Dark / System theme support:

### Desktop (macOS / Windows / Linux)
Native macOS Sequoia Split-View design following Apple HIG's One-Segmented-Control rule. See full specs: [Desktop High-Fidelity UI Design (V6)](docs/ui/desktop-ui-design.md).

| Send Workspace (Light) | History Gallery (Dark) |
| --- | --- |
| ![LanDrop Desktop Send](docs/ui/images/desktop-v6-send.jpg) | ![LanDrop Desktop History Dark](docs/ui/images/desktop-v6-history-dark.jpg) |
| **Transfer Queue** | **Standalone Settings** |
| ![LanDrop Desktop Queue](docs/ui/images/desktop-v6-queue.jpg) | ![LanDrop Desktop Settings](docs/ui/images/desktop-v6-settings.jpg) |

### Mobile (iOS / Android)
See the detailed design specification: [Mobile High-Fidelity UI Design](docs/ui/mobile-ui-design.md).

![LanDrop Mobile High-Fidelity UI Mockup](docs/ui/images/mobile-ui-mockup.jpg)

## Repository Structure

```text
LanDrop/
├── desktop/                 # Flutter desktop app (macOS / Windows / Linux)
│   ├── lib/
│   │   ├── core/            # Protocols (protocol/), models, storage, desktop integration
│   │   ├── l10n/            # Localization (zh-Hans / zh-Hant / en)
│   │   ├── state/           # DesktopController state management & transfer scheduling
│   │   └── ui/              # Liquid Glass theme & workspace UI
│   └── test/                # Desktop unit tests (folder expansion & LDX loopback)
├── mobile/                  # Flutter mobile app (iOS / Android)
│   ├── lib/
│   │   ├── core/            # Byte-compatible protocols, models & iOS sandbox-resilient storage
│   │   ├── l10n/            # Localization (zh-Hans / zh-Hant / en)
│   │   ├── state/           # LanDropController mobile state management
│   │   └── ui/              # Discovery, send, history & settings screens
│   └── test/                # Mobile protocol & state unit tests
├── docs/
│   └── ui/                  # High-fidelity desktop & mobile UI design docs and mockups
├── scripts/                 # One-command packaging scripts (output to ./dist/)
│   ├── package_macos.sh     # macOS (.dmg) + Android (.apk) + iOS (.ipa)
│   ├── package_windows.ps1  # Windows (.zip)
│   └── package_linux.sh     # Linux (.tar.gz)
└── .github/workflows/
    └── build-all.yml        # GitHub Actions multi-platform build & release workflow
```

## Development & Testing

Prerequisites: Flutter SDK `>= 3.24` (Dart `>= 3.4`).

### Desktop (`desktop/`)

```bash
cd desktop
flutter pub get
flutter analyze
flutter test

# Run on your current OS
flutter run -d macos
flutter run -d windows
flutter run -d linux
```

### Mobile (`mobile/`)

```bash
cd mobile
flutter pub get
flutter analyze
flutter test

# Run on a connected device or emulator
flutter run
```

## Multi-Platform Packaging

All local packaging scripts output release artifacts to `./dist/` in the repository root.

| Target Platform | Local Command | Output Artifact |
| --- | --- | --- |
| macOS / Android / iOS | `./scripts/package_macos.sh` (add `--skip-build` to reuse latest builds) | `dist/LanDrop-*-macOS.dmg`<br>`dist/LanDrop-*-Android.apk`<br>`dist/LanDrop-*-iOS-dev.ipa` |
| Windows (x64) | `powershell -ExecutionPolicy Bypass -File .\scripts\package_windows.ps1` | `dist/LanDrop-*-Windows-x64.zip` |
| Linux (x64/arm64) | `./scripts/package_linux.sh` | `dist/LanDrop-*-Linux-*.tar.gz` |

> **Cloud Builds**: Push a `v*` tag or manually trigger **Actions → Build All Platforms** on GitHub to build macOS (`.dmg`), Windows (`.zip`), Linux (`.tar.gz`), Android (`.apk`), and unsigned iOS (`.ipa` for AltStore / SideStore / Sideloadly self-signing) in parallel.

## Wire Protocol Overview

```text
┌── Sender ──┐                                    ┌── Receiver ──┐
│ Discovery  │── UDP 45671 broadcast / /24 scan ─▶│ Discovery    │
│ HTTP       │── GET /whoami (capabilities) ─────▶│ HTTP 45672   │
│ LDX/1      │── TCP 45673 binary resumable ─────▶│ LDX  45673   │
│ (Fallback) │── POST /offer + /upload ──────────▶│ HTTP 45672   │
└────────────┘                                    └──────────────┘
```

- **Capability Negotiation**: Senders query `/whoami` first. If the peer advertises `ldx-stream-v1` with a valid `ldxPort`, transfers use TCP `45673` (`ldx/1`) with 64 KiB SHA-256 resume verification; otherwise they fall back to HTTP `/offer` + `/upload`.
- **Text Messages**: Delivered via `POST /message` with receiver-side `senderId:messageId` deduplication.

## Notes

- **Trusted LAN Only**: Transfers are direct plaintext over your local network with no external servers.
- **Firewall**: Allow UDP `45671` and TCP `45672` / `45673` on first launch (on Windows, allow both Private and Public network profiles).
- **macOS Local Network Permission**: On macOS 15+, grant Local Network access in *System Settings → Privacy & Security → Local Network* for packaged builds.
- **Linux Dependencies**: Building/running on Linux requires `libgtk-3-dev`, `libayatana-appindicator3-dev`, and `libkeybinder-3.0-dev` (or their runtime libraries).
