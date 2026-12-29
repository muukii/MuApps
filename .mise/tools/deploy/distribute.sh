#!/usr/bin/env bash
# Distribute uploaded builds to an app's external TestFlight groups with the
# same credentials as the upload. Arguments are passed to distribute.py.
set -euo pipefail

fail() { printf 'error: %s\n' "$*" >&2; exit 1; }

cd "$(dirname "${BASH_SOURCE[0]}")/../../.."
source .mise/tools/deploy/credentials.sh
resolve_asc_credentials

key_directory="$(mktemp -d)"
trap 'rm -rf -- "$key_directory"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
(umask 077; printf '%s\n' "$resolved_private_key" > "$key_directory/AuthKey.p8")
unset resolved_private_key

ASC_KEY_ID="$resolved_key_id" ASC_ISSUER_ID="$resolved_issuer_id" \
  ASC_PRIVATE_KEY_PATH="$key_directory/AuthKey.p8" \
  python3 .mise/tools/deploy/distribute.py "$@"
