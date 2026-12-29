#!/bin/sh
# Calculates `reference.json` with the app's own Swift and C++ code, on a Mac with
# Xcode. Run it after a change to the light in `Sources/Sky`.
set -eu
cd "$(dirname "$0")"
sky=../../../../ios/AmbientLight/Sources/Sky
build=$(mktemp -d)
trap 'rm -r "$build"' EXIT

xcrun clang++ -std=c++20 -O2 -c light.cpp -o "$build/light.o"
xcrun swiftc -O -swift-version 6 -default-isolation MainActor -import-objc-header light.h \
  "$sky/SkyClock.swift" "$sky/SkyComposition.swift" "$sky/SkyEphemeris.swift" \
  "$sky/SkyPalette.swift" "$sky/SkyPath.swift" "$sky/SkyPattern.swift" \
  main.swift "$build/light.o" -lc++ -o "$build/reference"
"$build/reference" > "$build/reference.json"
mv "$build/reference.json" reference.json
