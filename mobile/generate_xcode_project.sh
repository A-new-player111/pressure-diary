#!/usr/bin/env bash
# Generate RecoveryLab.xcodeproj from project.yml on macOS.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "缺少 XcodeGen。请先在 Mac 上运行：brew install xcodegen" >&2
  echo "如果安装了 Xcode 15.3+，也可以把 project.yml 作为备选；推荐直接使用 XcodeGen。" >&2
  exit 1
fi

xcodegen generate --spec project.yml --project RecoveryLab.xcodeproj
echo "已生成：$(pwd)/RecoveryLab.xcodeproj"
