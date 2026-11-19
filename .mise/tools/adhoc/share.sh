#!/usr/bin/env bash
set -euo pipefail

ipa="${1:?expected an absolute path to an exported IPA}"
[[ "$ipa" == /*.ipa && -s "$ipa" ]] || { echo "Missing exported IPA: $ipa" >&2; exit 1; }
: "${TUIST_PREVIEW_PROJECT:?set the private Tuist account/project}"
: "${GITHUB_STEP_SUMMARY:?expected the Actions job summary}"

tuist auth login
preview="$(tuist share "$ipa" --path .mise/tools/adhoc --track adhoc --json)"
url="$(jq -er '.url | select(type == "string" and startswith("https://"))' <<< "$preview")"
printf '[Install %s](%s)\n' "$(basename "$ipa" .ipa)" "$url" >> "$GITHUB_STEP_SUMMARY"
