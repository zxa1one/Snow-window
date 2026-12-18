#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Spec.app/Contents/MacOS"
cp -R Web "$tmp/Spec.app/Contents/Resources"
cp Info.plist "$tmp/Spec.app/Contents/"
swiftc -swift-version 5 -parse-as-library Sources/{HTTP,Desktop,Host}.swift Tests/Smoke.swift -o "$tmp/Spec.app/Contents/MacOS/YuanChuang"
"$tmp/Spec.app/Contents/MacOS/YuanChuang" "$tmp" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; rm -rf "$tmp"' EXIT
node Tests/test.cjs "$tmp"
wait "$pid"
