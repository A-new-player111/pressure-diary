#!/usr/bin/env bash
# Build a local Debug build for the paired iPhone + Apple Watch apps.
set -euo pipefail
cd "$(dirname "$0")"

TEAM_ID="${DEVELOPMENT_TEAM:-}"
if [[ -z "$TEAM_ID" ]]; then
  echo "请先设置 Apple Developer Team ID：export DEVELOPMENT_TEAM=XXXXXXXXXX" >&2
  exit 1
fi

if [[ ! -d RecoveryLab.xcodeproj ]]; then
  ./generate_xcode_project.sh
fi

xcodebuild \
  -project RecoveryLab.xcodeproj \
  -scheme RecoveryLab \
  -configuration Debug \
  -destination 'generic/platform=iOS' \
  -allowProvisioningUpdates \
  DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_STYLE=Automatic \
  build
