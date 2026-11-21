#!/usr/bin/env bash
set -euo pipefail

archive="${1:?path to a prepared iOS archive}"
output="${2:?IPA output path}"
: "${MUAPPS_ASC_KEY_ID:?}" "${MUAPPS_ASC_ISSUER_ID:?}" "${MUAPPS_ASC_PRIVATE_KEY:?}"

umask 077
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
key="$work/AuthKey.p8"
printf '%s\n' "$MUAPPS_ASC_PRIVATE_KEY" > "$key"
unset MUAPPS_ASC_PRIVATE_KEY

options="$work/ExportOptions.plist"
team_id="$(jq -er '.team_id' .mise/appstore-apps.json)"
plutil -create xml1 "$options"
plutil -insert method -string release-testing "$options"
plutil -insert destination -string export "$options"
plutil -insert signingStyle -string automatic "$options"
plutil -insert teamID -string "$team_id" "$options"
plutil -insert manageAppVersionAndBuildNumber -bool NO "$options"

xcodebuild -exportArchive \
  -archivePath "$archive" -exportPath "$work/export" -exportOptionsPlist "$options" \
  -allowProvisioningUpdates -authenticationKeyPath "$key" \
  -authenticationKeyID "$MUAPPS_ASC_KEY_ID" -authenticationKeyIssuerID "$MUAPPS_ASC_ISSUER_ID" \
  | xcbeautify

ipas=("$work"/export/*.ipa)
[[ ${#ipas[@]} == 1 && -s "${ipas[0]}" ]] || { echo "Expected one exported IPA." >&2; exit 1; }
mkdir -p "$(dirname "$output")"
mv "${ipas[0]}" "$output"
