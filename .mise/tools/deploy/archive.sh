#!/usr/bin/env bash
# Archive one platform and preserve target entitlements for Xcode distribution export.
set -euo pipefail

scheme="${1:?scheme}"
platform="${2:?platform}"
configuration="${3:?configuration}"
platform_output_path="${4:?output directory}"
shift 4
version_build_settings=("$@")
provided_entitlements_path="${MUAPPS_DEPLOY_ENTITLEMENTS_PATH:-}"
archive_path="$platform_output_path/${scheme}.xcarchive"
destination="generic/platform=$platform"

# Tuist app targets can own generated, source, or platform-specific entitlements.
# Prefer Support/<target>-<platform>.entitlements so a native Mac archive never
# inherits the iOS entitlement dictionary generated from the shared target.
find_entitlements() {
  local target_name="$1"
  local platform="$2"

  if [[ -n "$provided_entitlements_path" && "$target_name" == "$scheme" ]]; then
    printf '%s\n' "$provided_entitlements_path"
    return
  fi

  if [[ -f "${project_root}/Support/${target_name}-${platform}.entitlements" ]]; then
    printf '%s\n' "${project_root}/Support/${target_name}-${platform}.entitlements"
    return
  fi

  if [[ -f "${project_root}/Derived/Entitlements/${target_name}.entitlements" ]]; then
    printf '%s\n' "${project_root}/Derived/Entitlements/${target_name}.entitlements"
    return
  fi

  if [[ -f "${project_root}/Sources/${target_name}.entitlements" ]]; then
    printf '%s\n' "${project_root}/Sources/${target_name}.entitlements"
    return
  fi

  if [[ "$target_name" == "Verse" && -f "Apps/Verse/ios/Sources/YouTubeSubtitle.entitlements" ]]; then
    printf '%s\n' "Apps/Verse/ios/Sources/YouTubeSubtitle.entitlements"
    return
  fi

  return 1
}

sign_product() {
  local product_path="$1"
  local entitlements_file="$2"
  local product_name
  product_name="$(basename "$product_path")"

  if [[ -n "$entitlements_file" && -f "$entitlements_file" ]]; then
    local target_name="${3:?A target name is required to resolve entitlements}"
    local target_settings_path="$signing_settings_path/${target_name}.json"
    local resolved_entitlements_path="$signing_settings_path/${target_name}.entitlements"

    # A scheme's settings output includes its app, but not embedded extensions.
    # Query each extension against the same generated project and resolved SDK.
    if [[ ! -f "$target_settings_path" ]]; then
      xcodebuild -showBuildSettings -json \
        -project "$signing_project_path" \
        -target "$target_name" \
        -configuration "$configuration" \
        -sdk "$signing_sdk" \
        -skipMacroValidation \
        "${version_build_settings[@]}" \
        CODE_SIGN_STYLE=Manual \
        CODE_SIGN_IDENTITY="" \
        CODE_SIGNING_REQUIRED=NO \
        CODE_SIGNING_ALLOWED=NO \
        > "$target_settings_path"
    fi

    # Direct codesign does not expand $(...) placeholders. Preserve the actual
    # target's values before Xcode intersects entitlements with its store profile.
    python3 .mise/tools/deploy/entitlements.py resolve \
      --source "$entitlements_file" \
      --settings "$target_settings_path" \
      --target "$target_name" \
      --output "$resolved_entitlements_path"
    codesign --entitlements "$resolved_entitlements_path" --force --sign "-" "$product_path"
    python3 .mise/tools/deploy/entitlements.py verify \
      --product "$product_path" --expected "$resolved_entitlements_path"
    printf 'Signed and verified %s with entitlements: %s\n' "$product_name" "$resolved_entitlements_path"
  else
    codesign --force --sign "-" "$product_path"
    printf 'Signed %s without additional entitlements\n' "$product_name"
  fi
}

sign_nested_code() {
  local container_path="$1"
  local frameworks_path

  # iOS keeps nested code at the bundle root; macOS keeps it under Contents.
  for frameworks_path in \
    "${container_path}/Frameworks" \
    "${container_path}/Contents/Frameworks"; do
    [[ -d "$frameworks_path" ]] || continue

    local framework_path
    for framework_path in "${frameworks_path}"/*.framework; do
      [[ -d "$framework_path" ]] || continue
      sign_product "$framework_path" ""
    done

    local dylib_path
    for dylib_path in "${frameworks_path}"/*.dylib; do
      [[ -f "$dylib_path" ]] || continue
      sign_product "$dylib_path" ""
    done
  done
}

sign_archive() {
  local platform="$1"
  local archive_path="$2"
  local app_path="$archive_path/Products/Applications/${scheme}.app"
  local bundle_contents_path="$app_path"

  [[ -d "$app_path" ]] || { echo "App not found in ${platform} archive: $app_path" >&2; exit 1; }

  if [[ "$platform" == "macOS" ]]; then
    bundle_contents_path="${app_path}/Contents"
  fi

  # ExtensionKit products, including App Intents, live in Extensions rather
  # than PlugIns. Both need their own target's resolved entitlements.
  local plugins_path
  for plugins_path in "$bundle_contents_path/PlugIns" "$bundle_contents_path/Extensions"; do
    [[ -d "$plugins_path" ]] || continue
    local extension_path
    for extension_path in "${plugins_path}"/*.appex; do
      [[ -d "$extension_path" ]] || continue
      local extension_name
      local extension_entitlements
      extension_name="$(basename "$extension_path" .appex)"
      extension_entitlements="$(find_entitlements "$extension_name" "$platform" || true)"
      sign_nested_code "$extension_path"
      sign_product "$extension_path" "$extension_entitlements" "$extension_name"
    done
  done

  local app_entitlements
  app_entitlements="$(find_entitlements "$scheme" "$platform" || true)"
  sign_nested_code "$app_path"
  sign_product "$app_path" "$app_entitlements" "$scheme"
}

mkdir -p "$platform_output_path"
signing_settings_path="$platform_output_path/signing"
mkdir -p "$signing_settings_path"
xcodebuild -showBuildSettings -json \
  -workspace MuApps.xcworkspace \
  -scheme "$scheme" \
  -configuration "$configuration" \
  -destination "$destination" \
  -skipMacroValidation \
  "$@" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  > "$signing_settings_path/${scheme}.json"
signing_project_path="$(jq -er --arg target "$scheme" \
  '.[] | select(.target == $target) | .buildSettings.PROJECT_FILE_PATH' \
  "$signing_settings_path/${scheme}.json")"
signing_sdk="$(jq -er --arg target "$scheme" \
  '.[] | select(.target == $target) | .buildSettings.SDKROOT' \
  "$signing_settings_path/${scheme}.json")"
printf 'Archiving %s for %s\n' "$scheme" "$platform"
xcodebuild archive \
  -workspace MuApps.xcworkspace \
  -scheme "$scheme" \
  -configuration "$configuration" \
  -destination "$destination" \
  -archivePath "$archive_path" \
  -skipMacroValidation \
  "$@" \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO \
  | xcbeautify

project_root="$(dirname "$signing_project_path")"
sign_archive "$platform" "$archive_path"
