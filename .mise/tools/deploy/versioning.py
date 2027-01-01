"""Plan ASC versions, create missing versions, and verify archived bundles."""

import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys


PLATFORMS = {"iOS": "IOS", "macOS": "MAC_OS", "tvOS": "TV_OS"}
VERSION = re.compile(r"[0-9]+(?:\.[0-9]+){0,2}")
# While one version is on its way to the store, ASC refuses to create another.
IN_FLIGHT_STATES = {
  "ACCEPTED",
  "IN_REVIEW",
  "PENDING_APPLE_RELEASE",
  "PENDING_DEVELOPER_RELEASE",
  "PROCESSING_FOR_APP_STORE",
  "PROCESSING_FOR_DISTRIBUTION",
  "READY_FOR_REVIEW",
  "WAITING_FOR_EXPORT_COMPLIANCE",
  "WAITING_FOR_REVIEW",
}


def comparable(version):
  parts = [int(part) for part in version.split(".")]
  return tuple(parts + [0] * (3 - len(parts)))


def state(item):
  return item["attributes"].get("appVersionState") or item["attributes"].get("appStoreState")


def asc_json(*args):
  # Do not let a developer's saved profile, bearer token, or other ASC context
  # override the same key used by the deployment's Xcode export.
  env = {key: value for key, value in os.environ.items() if not key.startswith(("ASC_", "MUAPPS_ASC_"))}
  env.update({key: os.environ[key] for key in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY_PATH")})
  env.update(
    ASC_KEY_TYPE="team",
    ASC_BYPASS_KEYCHAIN="1",
    ASC_CONFIG_PATH=str(Path(env["ASC_PRIVATE_KEY_PATH"]).parent / "asc-config.json"),
  )
  try:
    result = subprocess.run(
      ["asc", *args, "--output", "json"], env=env, capture_output=True, text=True, timeout=300
    )
  except subprocess.TimeoutExpired as error:
    raise ValueError(f"asc {' '.join(args[:2])} timed out; no deployment will proceed") from error
  if result.returncode:
    # CLI diagnostics can contain server or authentication context. Do not
    # copy them into deployment logs that may outlive the credentials.
    raise ValueError(f"asc {' '.join(args[:2])} failed (exit {result.returncode}); check API access")
  try:
    response = json.loads(result.stdout)
  except json.JSONDecodeError as error:
    raise ValueError("asc returned invalid JSON") from error
  if not isinstance(response, dict):
    raise ValueError("asc returned an unexpected response")
  return response


def resources(response):
  data = response.get("data")
  if not isinstance(data, list) or any(
    not isinstance(item, dict) or not isinstance(item.get("attributes"), dict) for item in data
  ):
    raise ValueError("asc returned an invalid resource collection")
  links = response.get("links") or {}
  if not isinstance(links, dict) or links.get("next"):
    raise ValueError("asc returned incomplete pagination")
  return data


def resolve_app(bundle_id):
  apps = resources(asc_json("apps", "list", "--bundle-id", bundle_id, "--paginate"))
  if len(apps) != 1 or apps[0].get("attributes", {}).get("bundleId") != bundle_id:
    raise ValueError("Expected exactly one App Store Connect app matching the catalog bundle ID")
  app_id = apps[0].get("id", "")
  if not isinstance(app_id, str) or not re.fullmatch(r"[0-9]+", app_id):
    raise ValueError("App Store Connect app ID must be numeric")
  return app_id


def plan(bundle_id, platforms, next_version=None):
  if next_version is not None and not (isinstance(next_version, str) and VERSION.fullmatch(next_version)):
    raise ValueError("The catalog's next_version is invalid")
  app_id = resolve_app(bundle_id)

  selected = {}
  for platform in platforms:
    asc_platform = PLATFORMS[platform]
    versions = resources(
      asc_json("versions", "list", "--app", app_id, "--platform", asc_platform, "--paginate")
    )
    if any(item["attributes"].get("platform") != asc_platform for item in versions):
      raise ValueError(f"{platform}: unexpected version platform")
    matches = [
      item
      for item in versions
      if item.get("attributes", {}).get("platform") == asc_platform
      and state(item) == "PREPARE_FOR_SUBMISSION"
    ]
    if len(matches) > 1:
      raise ValueError(
        f"{platform}: expected exactly one PREPARE_FOR_SUBMISSION version; found {len(matches)}"
      )
    is_upload_only = False
    if matches:
      version = matches[0]["attributes"].get("versionString", "")
      version_id = matches[0].get("id")
      if (
        not isinstance(version, str)
        or not VERSION.fullmatch(version)
        or not isinstance(version_id, str)
        or not version_id
      ):
        raise ValueError(f"{platform}: invalid preparing version")
    else:
      numbers = []
      for item in versions:
        value = item["attributes"].get("versionString", "")
        if not isinstance(value, str) or not VERSION.fullmatch(value):
          raise ValueError(f"{platform}: invalid historical version")
        numbers.append([int(part) for part in value.split(".")])
      if numbers:
        latest = max(numbers, key=lambda parts: (tuple(parts + [0] * (3 - len(parts))), len(parts)))
        latest[-1] += 1
        version = ".".join(str(part) for part in latest)
      else:
        version = "1.0.0"
      version_id = None
      # A catalog's next_version counts until the store has reached it. Its builds
      # can go to TestFlight before ASC accepts the version itself.
      if next_version is not None and comparable(next_version) >= comparable(version):
        version = next_version
        is_upload_only = any(state(item) in IN_FLIGHT_STATES for item in versions)
    # Scan every version on this platform, including in-flight uploads.
    # In particular, macOS build numbers must not reset on a new version.
    next_build = asc_json(
      "builds",
      "next-build-number",
      "--app",
      app_id,
      "--platform",
      asc_platform,
      "--initial-build-number",
      "1",
    )
    build = next_build.get("nextBuildNumber", "")
    if not isinstance(build, str) or not VERSION.fullmatch(build) or int(build.split(".")[0]) < 1:
      raise ValueError(f"{platform}: invalid next build number")
    selected[platform] = {
      "version_id": version_id,
      "version": version,
      "build": build,
      "is_upload_only": is_upload_only,
    }
  return {"app_id": app_id, "bundle_id": bundle_id, "next_version": next_version, "platforms": selected}


def create_missing(expected):
  current = plan(expected["bundle_id"], expected["platforms"], expected["next_version"])
  if current != expected:
    raise ValueError("ASC version/build selection changed before version creation; rerun deployment")
  for platform, selection in expected["platforms"].items():
    if selection["version_id"] is None and not selection["is_upload_only"]:
      asc_json(
        "versions",
        "create",
        "--app",
        expected["app_id"],
        "--platform",
        PLATFORMS[platform],
        "--version",
        selection["version"],
        "--release-type",
        "MANUAL",
      )
  created = plan(expected["bundle_id"], expected["platforms"], expected["next_version"])
  for platform, selection in created["platforms"].items():
    previous = expected["platforms"][platform]
    if previous["is_upload_only"]:
      is_changed = selection != previous
    else:
      is_changed = (
        selection["version_id"] is None
        or selection["version"] != previous["version"]
        or selection["build"] != previous["build"]
        or (previous["version_id"] is not None and selection != previous)
      )
    if is_changed:
      raise ValueError(f"{platform}: ASC version/build selection changed during version creation")
  if created["app_id"] != expected["app_id"]:
    raise ValueError("ASC app changed during version creation")
  return created


def verify(product, bundle_id, version, build):
  if not product.is_dir():
    raise ValueError("Archived app is missing")
  for bundle in [product, *sorted(product.rglob("*.appex"))]:
    info = bundle / "Contents/Info.plist" if (bundle / "Contents").is_dir() else bundle / "Info.plist"
    with info.open("rb") as file:
      values = plistlib.load(file)
    if bundle == product and values.get("CFBundleIdentifier") != bundle_id:
      raise ValueError("Archived app bundle ID does not match the App Store Connect selection")
    if values.get("CFBundleShortVersionString") != version or values.get("CFBundleVersion") != build:
      raise ValueError(f"Archived {bundle.name} version/build does not match the App Store Connect plan")


def main():
  parser = argparse.ArgumentParser(description=__doc__)
  subparsers = parser.add_subparsers(dest="command", required=True)
  planner = subparsers.add_parser("plan")
  planner.add_argument("--bundle-id", required=True)
  planner.add_argument("--platform", choices=PLATFORMS, action="append", required=True)
  planner.add_argument("--next-version")
  creator = subparsers.add_parser("create-missing")
  creator.add_argument("--plan", type=Path, required=True)
  verifier = subparsers.add_parser("verify")
  verifier.add_argument("--product", type=Path, required=True)
  verifier.add_argument("--bundle-id", required=True)
  verifier.add_argument("--version", required=True)
  verifier.add_argument("--build", required=True)
  args = parser.parse_args()
  try:
    if args.command == "plan":
      print(json.dumps(plan(args.bundle_id, args.platform, args.next_version), sort_keys=True))
    elif args.command == "create-missing":
      print(json.dumps(create_missing(json.loads(args.plan.read_text())), sort_keys=True))
    else:
      verify(args.product, args.bundle_id, args.version, args.build)
  except (ValueError, OSError, KeyError, TypeError) as error:
    print(f"error: {error}", file=sys.stderr)
    return 1
  return 0


if __name__ == "__main__":
  sys.exit(main())
