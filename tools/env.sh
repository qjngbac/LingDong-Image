#!/usr/bin/env bash
# StyleTransfer 开发环境变量（必须 source，不要直接执行）
# 用法: source /d/material-zcode/StyleTransfer/tools/env.sh
export JAVA_HOME="D:\phoneapp\downloads\jdk-17"
export ANDROID_HOME="D:\phoneapp\downloads\android-sdk"
export ANDROID_AVD_HOME="D:\phoneapp\downloads\android-avd"
export PUB_HOSTED_URL=https://pub.flutter-io.cn
export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
# 按约定：下载/缓存一律放本工作区
export PUB_CACHE="D:\material-zcode\StyleTransfer\.pub-cache"
export GRADLE_USER_HOME="D:\material-zcode\StyleTransfer\.gradle"
export PATH="$PATH:/d/phoneapp/downloads/flutter/bin:/d/phoneapp/downloads/android-sdk/platform-tools:/d/phoneapp/downloads/android-sdk/emulator"

# 只报错不退出：本文件是被 source 的，set -e 会连带终止调用方会话
for pair in "JAVA_HOME:$JAVA_HOME" "ANDROID_HOME:$ANDROID_HOME" "PUB_CACHE:$PUB_CACHE"; do
  name="${pair%%:*}"
  unix="$(printf '%s' "${pair#*:}" | sed 's|\\|/|g')"
  if [ ! -d "$unix" ]; then
    echo "[env] 警告: $name 指向的目录不存在 -> $unix" >&2
  fi
done
if ! command -v flutter >/dev/null 2>&1; then
  echo "[env] 警告: PATH 里找不到 flutter，请检查 tools/env.sh 的 SDK 路径" >&2
fi
