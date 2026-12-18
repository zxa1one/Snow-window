#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="远窗.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
swiftc -swift-version 5 -target arm64-apple-macos14.0 -parse-as-library Sources/*.swift -o "$app/MacOS/YuanChuang"
cp Info.plist "$app/"
cp Web/* "$app/Resources/"
codesign --force --sign - "远窗.app"
codesign --verify --strict "远窗.app"
echo "已生成 远窗.app"
