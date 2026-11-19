# Sourced by CI before resolving the private Swift package.
if [[ -z "$MUAPPS_SWIFT_PACKAGE_READ_TOKEN" ]]; then
  echo "Set SWIFT_PACKAGE_READ_TOKEN with Contents: read access to VergeGroup/swift-cloud-kit-stack. See docs/APPSTORE_DEPLOYMENT.md." >&2
  exit 1
fi
encoded_token="$(printf 'x-access-token:%s' "$MUAPPS_SWIFT_PACKAGE_READ_TOKEN" | base64 | tr -d '\n')"
printf '::add-mask::%s\n' "$encoded_token"
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=http.https://github.com/VergeGroup/swift-cloud-kit-stack.extraheader
export GIT_CONFIG_VALUE_0="AUTHORIZATION: basic $encoded_token"
export GIT_TERMINAL_PROMPT=0
unset encoded_token
unset MUAPPS_SWIFT_PACKAGE_READ_TOKEN
