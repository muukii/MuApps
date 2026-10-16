#!/bin/sh
# Compiles the production CandleFlame model with its checks and runs them.
# Usage: Apps/AmbientLight/Tools/CandleFlame/verify.sh [trace.csv]
set -eu

tools=$(cd "$(dirname "$0")" && pwd)
sources="$tools/../../Sources/Patterns/Candle"
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT

xcrun swiftc -O -swift-version 6 \
  "$sources/CandleFlame.swift" "$tools/main.swift" \
  -o "$build/verify-candle-flame"
"$build/verify-candle-flame" "$@"
