#!/usr/bin/env bash
# 本地构建（需要 macOS + Xcode + xcodegen）。
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

command -v xcodegen >/dev/null 2>&1 || { echo "需要 xcodegen：brew install xcodegen" >&2; exit 1; }
command -v xcodebuild >/dev/null 2>&1 || { echo "需要 Xcode" >&2; exit 1; }

xcodegen generate

xcodebuild \
  -project Phiedit2573.xcodeproj \
  -scheme Phiedit2573 \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build

APP="$(find build/DerivedData/Build/Products/Release-iphoneos -maxdepth 1 -name '*.app' | head -1)"
[ -n "$APP" ] || { echo "FAIL: 没有生成 .app" >&2; exit 1; }

rm -rf Payload && mkdir -p Payload
cp -R "$APP" Payload/
zip -qry Phiedit2573-unsigned.ipa Payload
echo "OK: Phiedit2573-unsigned.ipa"
