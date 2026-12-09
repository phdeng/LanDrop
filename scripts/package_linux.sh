#!/usr/bin/env bash
# LanDrop Linux 打包脚本：在 Linux 环境下编译并输出 tar.gz 包到项目根目录 ./dist/
# 前置依赖：Flutter SDK、clang、cmake、ninja-build、pkg-config、libgtk-3-dev、libayatana-appindicator3-dev、libkeybinder-3.0-dev
# 用法：./scripts/package_linux.sh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DESKTOP_DIR="$ROOT_DIR/desktop"
DIST_DIR="$ROOT_DIR/dist"
ARCH="$(uname -m)"

DESKTOP_VER="$(awk '/^version:/{split($2,a,"+"); print a[1]; exit}' "$DESKTOP_DIR/pubspec.yaml")"
mkdir -p "$DIST_DIR"

echo "==> 编译 Linux Release ($ARCH)..."
(
  cd "$DESKTOP_DIR"
  flutter pub get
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
PKG_NAME="LanDrop-${DESKTOP_VER}-Linux-${ARCH}"
cp -R "$BUNDLE_DIR" "$STAGE_DIR/$PKG_NAME"

TAR_DST="$DIST_DIR/${PKG_NAME}.tar.gz"
rm -f "$TAR_DST"
tar -C "$STAGE_DIR" -czf "$TAR_DST" "$PKG_NAME"

(cd "$DIST_DIR" && sha256sum "${PKG_NAME}.tar.gz" > SHA256SUMS-linux.txt)
echo "打包完成: $TAR_DST"
