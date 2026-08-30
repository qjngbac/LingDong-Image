#!/usr/bin/env bash
# 一键打包：构建 release 分包 APK 并按"灵动图片_v<版本>_<abi>.apk"放到工作区根目录
# 用法: bash tools/package.sh
set -e

HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
cd "$HERE/../app"

VER=$(grep '^version:' pubspec.yaml | cut -d' ' -f2 | cut -d'+' -f1)
echo "== 灵动图片 v$VER 打包 =="

flutter build apk --release --split-per-abi

ROOT="$HERE/.."
cp build/app/outputs/flutter-apk/app-arm64-v8a-release.apk "$ROOT/灵动图片_v${VER}_arm64.apk"
cp build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk "$ROOT/灵动图片_v${VER}_arm32.apk"

echo "== 完成 =="
ls -lh "$ROOT"/灵动图片_v${VER}_*.apk
