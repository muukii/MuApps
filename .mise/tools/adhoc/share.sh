#!/usr/bin/env bash
set -euo pipefail

ipa="${1:?expected an absolute path to an exported IPA}"
[[ "$ipa" == /*.ipa && -s "$ipa" ]] || { echo "Missing exported IPA: $ipa" >&2; exit 1; }
if [[ "${GITHUB_ACTIONS:-}" != true ]]; then
  exec tuist share "$ipa" --track adhoc
fi

: "${GITHUB_STEP_SUMMARY:?expected the Actions job summary}"
tuist auth login
preview="$(tuist share "$ipa" --track adhoc --json)"
url="$(jq -er '.url | select(type == "string" and startswith("https://"))' <<< "$preview")"
printf '[Install %s](%s)\n' "$(basename "$ipa" .ipa)" "$url" >> "$GITHUB_STEP_SUMMARY"
