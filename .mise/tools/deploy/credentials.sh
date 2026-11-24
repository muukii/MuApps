#!/usr/bin/env bash
validate_credential_values() {
  local key_id="$1"
  local issuer_id="$2"
  local private_key_content="$3"

  [[ "$key_id" =~ ^[A-Za-z0-9]{10}$ ]] || fail "The resolved App Store Connect Key ID has an unexpected format."
  [[ "$issuer_id" =~ ^[A-Fa-f0-9]{8}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{4}-[A-Fa-f0-9]{12}$ ]] || fail "The resolved App Store Connect Issuer ID has an unexpected format."
  [[ "$private_key_content" == *"BEGIN PRIVATE KEY"* ]] || fail "The resolved App Store Connect private key is not a valid p8 PEM document."
}

read_op_secret() {
  local reference="$1"

  if [[ -n "${MUAPPS_OP_ACCOUNT:-}" ]]; then
    op read "$reference" --account "$MUAPPS_OP_ACCOUNT"
  else
    op read "$reference"
  fi
}

resolve_asc_credentials() {
  if [[ -n "${MUAPPS_ASC_KEY_ID:-}${MUAPPS_ASC_ISSUER_ID:-}${MUAPPS_ASC_PRIVATE_KEY:-}" || "${GITHUB_ACTIONS:-}" == "true" ]]; then
    for credential_name in MUAPPS_ASC_KEY_ID MUAPPS_ASC_ISSUER_ID MUAPPS_ASC_PRIVATE_KEY; do
      [[ -n "${!credential_name:-}" ]] || fail "Missing ${credential_name}. Supply all three App Store Connect environment credentials."
    done
    credential_source="environment"
    resolved_key_id="$MUAPPS_ASC_KEY_ID"
    resolved_issuer_id="$MUAPPS_ASC_ISSUER_ID"
    resolved_private_key="$MUAPPS_ASC_PRIVATE_KEY"
  else
    command -v op >/dev/null || fail "Required command is unavailable: op"
    for reference_name in MUAPPS_ASC_KEY_ID_OP_REF MUAPPS_ASC_ISSUER_ID_OP_REF MUAPPS_ASC_PRIVATE_KEY_OP_REF; do
      [[ -n "${!reference_name:-}" ]] || fail "Missing ${reference_name}. Copy .mise.local.toml.example to .mise.local.toml and configure it."
    done
    credential_source="1Password"
    resolved_key_id="$(read_op_secret "$MUAPPS_ASC_KEY_ID_OP_REF")"
    resolved_issuer_id="$(read_op_secret "$MUAPPS_ASC_ISSUER_ID_OP_REF")"
    resolved_private_key="$(read_op_secret "$MUAPPS_ASC_PRIVATE_KEY_OP_REF")"
  fi
  unset MUAPPS_ASC_KEY_ID MUAPPS_ASC_ISSUER_ID MUAPPS_ASC_PRIVATE_KEY
  validate_credential_values "$resolved_key_id" "$resolved_issuer_id" "$resolved_private_key"
}
