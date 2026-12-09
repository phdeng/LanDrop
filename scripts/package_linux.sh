#!/usr/bin/env bash
# LanDrop Linux / Ubuntu 打包脚本：编译 Linux Release 并输出 Ubuntu .deb 与通用 .tar.gz 到 ./dist/
# 前置依赖：Flutter SDK、clang、cmake、ninja-build、pkg-config、libgtk-3-dev、libayatana-appindicator3-dev、libkeybinder-3.0-dev、dpkg-deb
# 用法：./scripts/package_linux.sh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DESKTOP_DIR="$ROOT_DIR/desktop"
DIST_DIR="$ROOT_DIR/dist"
ARCH="$(uname -m)"

case "$ARCH" in
  x86_64)  DEB_ARCH="amd64" ;;
  aarch64) DEB_ARCH="arm64" ;;
  *)       DEB_ARCH="$ARCH" ;;
esac

DESKTOP_VER="$(awk '/^version:/{split($2,a,"+"); print a[1]; exit}' "$DESKTOP_DIR/pubspec.yaml")"
mkdir -p "$DIST_DIR"

echo "==> 编译 Linux Release ($ARCH)..."
(
  cd "$DESKTOP_DIR"
  flutter pub get
  flutter analyze
  flutter test
  flutter build linux --release
)

BUNDLE_DIR="$DESKTOP_DIR/build/linux/${ARCH/x86_64/x64}/release/bundle"
if [ ! -d "$BUNDLE_DIR" ]; then
  # 兜底匹配 arm64 / x64
  BUNDLE_DIR="$(find "$DESKTOP_DIR/build/linux" -type d -path '*/release/bundle' | head -n 1)"
fi

if [ -z "$BUNDLE_DIR" ] || [ ! -d "$BUNDLE_DIR" ]; then
  echo "错误: 未找到 Linux Release bundle 目录" >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

# 1) 通用 Linux tar.gz 包
PKG_NAME="LanDrop-${DESKTOP_VER}-Linux-${ARCH}"
cp -R "$BUNDLE_DIR" "$STAGE_DIR/$PKG_NAME"
TAR_DST="$DIST_DIR/${PKG_NAME}.tar.gz"
rm -f "$TAR_DST"
tar -C "$STAGE_DIR" -czf "$TAR_DST" "$PKG_NAME"
echo "==> 已产出通用包: $TAR_DST"

# 2) Ubuntu / Debian 原生 .deb 安装包（兼容 Ubuntu 22.04 / 24.04 LTS）
DEB_DST=""
if command -v dpkg-deb >/dev/null 2>&1; then
  DEB_ROOT="$STAGE_DIR/deb-root"
  mkdir -p \
    "$DEB_ROOT/DEBIAN" \
    "$DEB_ROOT/opt/landrop" \
    "$DEB_ROOT/usr/bin" \
    "$DEB_ROOT/usr/share/applications" \
    "$DEB_ROOT/usr/share/icons/hicolor/512x512/apps"

  cp -R "$BUNDLE_DIR"/. "$DEB_ROOT/opt/landrop/"
  chmod +x "$DEB_ROOT/opt/landrop/landrop_desktop"
  ln -sf /opt/landrop/landrop_desktop "$DEB_ROOT/usr/bin/landrop"

  if [ -f "$DESKTOP_DIR/assets/app-icon.png" ]; then
    cp "$DESKTOP_DIR/assets/app-icon.png" "$DEB_ROOT/usr/share/icons/hicolor/512x512/apps/landrop.png"
  fi

  cat > "$DEB_ROOT/usr/share/applications/com.landrop.landrop_desktop.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=LanDrop
GenericName=LAN File Transfer
Comment=Fast, serverless LAN file, image, and text transfer
Exec=/opt/landrop/landrop_desktop %U
Icon=landrop
Terminal=false
Categories=Network;Utility;FileTransfer;
Keywords=LAN;Drop;Transfer;Share;File;
StartupNotify=true
StartupWMClass=com.landrop.landrop_desktop
EOF

  INSTALLED_KB="$(du -sk "$DEB_ROOT/opt/landrop" | awk '{print $1}')"
  cat > "$DEB_ROOT/DEBIAN/control" <<EOF
Package: landrop
Version: ${DESKTOP_VER}
Section: net
Priority: optional
Architecture: ${DEB_ARCH}
Installed-Size: ${INSTALLED_KB}
Maintainer: LanDrop <noreply@github.com>
Depends: libgtk-3-0t64 | libgtk-3-0, libayatana-appindicator3-1, libkeybinder-3.0-0, xdg-utils
Recommends: gnome-screenshot | xfce4-screenshooter | scrot
Homepage: https://github.com/phdeng/LanDrop
Description: Fast LAN file, screenshot, and text transfer desktop client
 LanDrop transfers files, folders, screenshots, and text over your local
 network with zero cloud dependency and LDX/1 resumable streaming.
EOF

  cat > "$DEB_ROOT/DEBIAN/postinst" <<'EOF'
#!/bin/sh
set -e
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -f /usr/share/icons/hicolor || true
fi
EOF
  chmod 0755 "$DEB_ROOT/DEBIAN/postinst"

  cat > "$DEB_ROOT/DEBIAN/postrm" <<'EOF'
#!/bin/sh
set -e
if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database -q /usr/share/applications || true
fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -f /usr/share/icons/hicolor || true
fi
EOF
  chmod 0755 "$DEB_ROOT/DEBIAN/postrm"

  DEB_NAME="LanDrop-${DESKTOP_VER}-Ubuntu-${DEB_ARCH}.deb"
  DEB_DST="$DIST_DIR/$DEB_NAME"
  rm -f "$DEB_DST"
  dpkg-deb --build --root-owner-group "$DEB_ROOT" "$DEB_DST"
  echo "==> 已产出 Ubuntu 安装包: $DEB_DST"
fi

(
  cd "$DIST_DIR"
  if [ -n "$DEB_DST" ] && [ -f "$DEB_DST" ]; then
    sha256sum "$(basename "$TAR_DST")" "$(basename "$DEB_DST")" > SHA256SUMS-linux.txt
  else
    sha256sum "$(basename "$TAR_DST")" > SHA256SUMS-linux.txt
  fi
)
echo "打包完成。"
