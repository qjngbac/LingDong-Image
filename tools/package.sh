#!/usr/bin/env bash
# 一键打包：构建 release 分包 APK，按"灵动图片_v<版本>_<abi>.apk"放到工作区根目录，
# 同时写出 .sha256（重新打包会覆盖同名 APK，没有校验值就无法确认手里是哪个包）。
# 用法: bash tools/package.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
source "$HERE/env.sh"
cd "$HERE/../app"

command -v flutter >/dev/null 2>&1 || {
  echo "打包失败: 找不到 flutter，请先检查 tools/env.sh 里的 SDK 路径" >&2
  exit 1
}

VER="$(grep '^version:' pubspec.yaml | cut -d' ' -f2 | cut -d'+' -f1 || true)"
if [ -z "$VER" ]; then
  echo "打包失败: 未能从 app/pubspec.yaml 解析出版本号" >&2
  exit 1
fi
echo "== 灵动图片 v$VER 打包 =="

flutter build apk --release --split-per-abi

SRC="build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
[ -f "$SRC" ] || {
  echo "打包失败: 构建产物不存在 -> $SRC" >&2
  exit 1
}

ROOT="$HERE/.."
OUT="$ROOT/灵动图片_v${VER}_arm64.apk"
cp "$SRC" "$OUT"
sha256sum "$OUT" | awk '{print $1}' > "$OUT.sha256"

echo "== 完成 =="
ls -lh "$OUT"
echo "SHA-256: $(cat "$OUT.sha256")"
