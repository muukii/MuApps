#!/usr/bin/env bash
set -euo pipefail

status="$(git -c status.showUntrackedFiles=normal status --porcelain=v1 --ignore-submodules=none)"

# Tuist generates Brightroom.xcodeproj and Derived, untracked, inside the
# Brightroom submodule, whose .gitignore does not list them; GradingKit's
# .gitignore lists what Tuist writes there. Succeeds when they are the
# Brightroom submodule's only change, and fails when Git cannot tell.
brightroom_has_only_generated_outputs() {
  local tracked other
  tracked="$(git status --porcelain=v1 --ignore-submodules=untracked -- submodules/Brightroom)" || return 1
  other="$(git -C submodules/Brightroom -c status.showUntrackedFiles=normal status --porcelain=v1 --ignore-submodules=none -- . ':(exclude)Brightroom.xcodeproj' ':(exclude)Derived')" || return 1
  [[ -z "$tracked$other" ]]
}

dirty=""
while IFS= read -r line; do
  if [[ "$line" == ' M submodules/Brightroom' ]] && brightroom_has_only_generated_outputs; then
    continue
  fi
  dirty+="$line"$'\n'
done <<< "$status"
printf '%s' "$dirty"
