#!/usr/bin/env bash
set -euo pipefail

status="$(git -c status.showUntrackedFiles=normal status --porcelain=v1 --ignore-submodules=none)"

# Tuist generates two untracked directories inside each package submodule it
# converts: the package's Xcode project and Derived. Succeeds when they are the
# submodule's only change, and fails when Git cannot tell.
has_only_generated_outputs() {
  local submodule="$1" project="$2"
  local tracked other
  tracked="$(git status --porcelain=v1 --ignore-submodules=untracked -- "$submodule")" || return 1
  other="$(git -C "$submodule" -c status.showUntrackedFiles=normal status --porcelain=v1 --ignore-submodules=none -- . ":(exclude)$project" ':(exclude)Derived')" || return 1
  [[ -z "$tracked$other" ]]
}

dirty=""
while IFS= read -r line; do
  case "$line" in
    ' M submodules/Brightroom')
      has_only_generated_outputs submodules/Brightroom Brightroom.xcodeproj && continue ;;
    ' M submodules/BrightroomGradingKit')
      has_only_generated_outputs submodules/BrightroomGradingKit BrightroomGradingKit.xcodeproj && continue ;;
  esac
  dirty+="$line"$'\n'
done <<< "$status"
printf '%s' "$dirty"
