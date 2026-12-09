#!/usr/bin/env bash
# LanDrop macOS 本机打包脚本：统一输出 macOS (.dmg)、Android (.apk)、iOS (.ipa) 到项目根目录 ./dist/
# 用法：
#   ./scripts/package_macos.sh             # 重新编译全部三端并打包到 ./dist/
#   ./scripts/package_macos.sh --skip-build # 直接复用现有最新 Release 产物打包到 ./dist/

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
SKIP_BUILD=false

for arg in "$@"; do
  case "$arg" in
    --skip-build) SKIP_BUILD=true ;;
    *)
      echo "未知参数: $arg" >&2
      echo "用法: $0 [--skip-build]" >&2
      exit 1
      ;;
  esac
done

# 兼容本机用户目录工具链（不污染系统全局环境）
export RUBYOPT="${RUBYOPT:--rlogger}"
[ -d "$HOME/development/jdk17/Contents/Home" ] && export JAVA_HOME="${JAVA_HOME:-$HOME/development/jdk17/Contents/Home}"
[ -d "$HOME/Library/Android/sdk" ] && export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export PATH="$HOME/.gem/ruby/2.6.0/bin:${JAVA_HOME:+$JAVA_HOME/bin:}${ANDROID_HOME:+$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:}$HOME/development/flutter/bin:$PATH"

DESKTOP_VER="$(awk '/^version:/{split($2,a,"+"); print a[1]; exit}' "$ROOT_DIR/desktop/pubspec.yaml")"
MOBILE_VER="$(awk '/^version:/{split($2,a,"+"); print a[1]; exit}' "$ROOT_DIR/mobile/pubspec.yaml")"

mkdir -p "$DIST_DIR"

# 1. 编译（除非指定 --skip-build）
if [ "$SKIP_BUILD" = false ]; then
  echo "==> [1/3] 编译 macOS Release..."
  (cd "$ROOT_DIR/desktop" && flutter build macos --release)

  echo "==> [2/3] 编译 Android Release APK..."
  (cd "$ROOT_DIR/mobile" && flutter build apk --release)

  echo "==> [3/3] 编译 iOS Release..."
  if [ -d "$ROOT_DIR/mobile/ios/Runner.xcworkspace" ]; then
    (cd "$ROOT_DIR/mobile" && xcodebuild \
      -workspace ios/Runner.xcworkspace \
      -scheme Runner \
      -configuration Release \
      -sdk iphoneos \
      -allowProvisioningUpdates \
      CONFIGURATION_BUILD_DIR="$ROOT_DIR/mobile/build/ios/iphoneos" \
      build >/dev/null)
  fi
fi

# 2. 打包 macOS DMG
MAC_APP="$ROOT_DIR/desktop/build/macos/Build/Products/Release/landrop_desktop.app"
if [ -d "$MAC_APP" ]; then
  echo "==> 生成 macOS DMG..."
  STAGE_DMG="$(mktemp -d)"
  trap 'rm -rf "$STAGE_DMG"' EXIT
  cp -R "$MAC_APP" "$STAGE_DMG/LanDrop.app"
  ln -s /Applications "$STAGE_DMG/Applications"
  DMG_PATH="$DIST_DIR/LanDrop-${DESKTOP_VER}-macOS.dmg"
  rm -f "$DMG_PATH"
  hdiutil create \
    -volname "LanDrop ${DESKTOP_VER}" \
    -srcfolder "$STAGE_DMG" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null
  rm -rf "$STAGE_DMG"
  echo "    已产出: $DMG_PATH"
else
  echo "警告: 未找到 $MAC_APP，跳过 macOS 打包" >&2
fi

# 3. 归档 Android APK
APK_SRC="$ROOT_DIR/mobile/build/app/outputs/flutter-apk/app-release.apk"
if [ -f "$APK_SRC" ]; then
  echo "==> 归档 Android APK..."
  APK_DST="$DIST_DIR/LanDrop-${MOBILE_VER}-Android.apk"
  cp -f "$APK_SRC" "$APK_DST"
  echo "    已产出: $APK_DST"
else
  echo "警告: 未找到 $APK_SRC，跳过 Android 打包" >&2
fi

# 4. 打包 iOS IPA（个人签名测试包）
IOS_APP="$ROOT_DIR/mobile/build/ios/iphoneos/Runner.app"
if [ -d "$IOS_APP" ]; then
  echo "==> 生成 iOS IPA..."
  STAGE_IPA="$(mktemp -d)"
  mkdir -p "$STAGE_IPA/Payload"
  cp -R "$IOS_APP" "$STAGE_IPA/Payload/Runner.app"
  IPA_DST="$DIST_DIR/LanDrop-${MOBILE_VER}-iOS-dev.ipa"
  rm -f "$IPA_DST"
  (cd "$STAGE_IPA" && zip -qry "$IPA_DST" Payload)
  rm -rf "$STAGE_IPA"
  echo "    已产出: $IPA_DST"
else
  echo "警告: 未找到 $IOS_APP，跳过 iOS 打包" >&2
fi

# 5. 生成 SHA256 校验清单
echo "==> 生成 SHA256SUMS.txt..."
(
  cd "$DIST_DIR"
  rm -f SHA256SUMS.txt
  shasum -a 256 LanDrop-* > SHA256SUMS.txt
)

echo ""
echo "打包完成，产物清单："
ls -lh "$DIST_DIR"
