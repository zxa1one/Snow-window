#!/bin/bash
# 启动演示主机（仅模拟窗口，不读取真实屏幕），供 iOS 模拟器联调。
# 用法：Tests/demo-host.sh [工作目录]，默认 /tmp/yuanchuang-demo
set -euo pipefail
cd "$(dirname "$0")/.."
dir="${1:-/tmp/yuanchuang-demo}"
mkdir -p "$dir"
rm -f "$dir/link" "$dir/events" "$dir/cmd"
app="$dir/DemoHost.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp Web/* "$app/Resources/"
cp Info.plist "$app/"
swiftc -swift-version 5 -parse-as-library Sources/{HTTP,Desktop,Host}.swift Tests/DemoHost.swift -o "$app/MacOS/YuanChuang"
exec "$app/MacOS/YuanChuang" "$dir" "${@:2}"
