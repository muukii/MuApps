#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
mode="${1:-run}"
scheme=ChatGPTPlanDemo
build=(-workspace MuApps.xcworkspace -scheme "$scheme" -configuration Debug -destination platform=macOS)

tuist install
tuist generate --no-open
xcodebuild "${build[@]}" build
app="$(xcodebuild "${build[@]}" -showBuildSettings -json | /usr/bin/plutil -extract 0.buildSettings.TARGET_BUILD_DIR raw -)/$scheme.app"
binary="$app/Contents/MacOS/$scheme"
test -x "$binary"
# Only restart this build. The iOS Simulator can be running a second demo.
pkill -f "^$binary( |$)" || true

case "$mode" in
  run) /usr/bin/open -n "$app" ;;
  --verify)
    /usr/bin/open -n "$app"
    sleep 2
    pgrep -f "^$binary( |$)"
    ;;
  --debug) lldb -- "$binary" ;;
  --logs)
    /usr/bin/open -n "$app"
    /usr/bin/log stream --info --style compact --predicate 'process == "ChatGPTPlanDemo"'
    ;;
  --telemetry)
    /usr/bin/open -n "$app"
    /usr/bin/log stream --info --style compact --predicate 'subsystem == "app.muukii.chatgptplandemo"'
    ;;
  *) echo "usage: $0 [run|--verify|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac
