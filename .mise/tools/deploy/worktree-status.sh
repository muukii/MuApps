#!/usr/bin/env bash
set -euo pipefail

status="$(git -c status.showUntrackedFiles=normal status --porcelain=v1 --ignore-submodules=none)"
# Tuist generates these two untracked directories inside the Brightroom submodule.
if [[ "$status" == ' M submodules/Brightroom' ]]; then
  tracked="$(git status --porcelain=v1 --ignore-submodules=untracked -- submodules/Brightroom)"
  other="$(git -C submodules/Brightroom -c status.showUntrackedFiles=normal status --porcelain=v1 --ignore-submodules=none -- . ':(exclude)Brightroom.xcodeproj' ':(exclude)Derived')"
  if [[ -z "$tracked$other" ]]; then exit 0; fi
fi
printf '%s\n' "$status"
