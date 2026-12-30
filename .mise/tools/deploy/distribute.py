"""Give uploaded builds to the external TestFlight groups configured for an app."""

import argparse
import json
import os
from pathlib import Path
import sys
import time

from versioning import PLATFORMS, VERSION, asc_json, resolve_app, resources


ROOT = Path(__file__).resolve().parents[3]
POLL_SECONDS = 60
# States of a build that external groups can be attached to. Only the first one
# still needs a beta review submission.
NEEDS_REVIEW = "READY_FOR_BETA_SUBMISSION"
ASSIGNABLE = (NEEDS_REVIEW, "BETA_APPROVED", "READY_FOR_BETA_TESTING", "READY_FOR_TESTING", "IN_BETA_TESTING")
IN_REVIEW = ("WAITING_FOR_BETA_REVIEW", "IN_BETA_REVIEW")


def configured_groups(app):
  """No setting means the app never reaches external testers."""
  groups = app.get("testflight_external_groups", [])
  if (
    not isinstance(groups, list)
    # The CLI separates group arguments with commas, so IDs are what it receives;
    # names are only matched here and may contain anything but surrounding space.
    or any(not isinstance(name, str) or not name or name != name.strip() for name in groups)
    or len(groups) != len(set(groups))
  ):
    raise ValueError("testflight_external_groups must be a duplicate-free list of group names")
  return groups


def parse_builds(app, text):
  builds = json.loads(text)
  if not isinstance(builds, dict) or not builds:
    raise ValueError("--builds must map platforms to a version and build")
  for platform, selection in builds.items():
    if platform not in app["platforms"]:
      raise ValueError(f"{app['name']} does not configure platform '{platform}'")
    if not isinstance(selection, dict) or any(
      not isinstance(selection.get(key), str) or not VERSION.fullmatch(selection[key]) for key in ("version", "build")
    ):
      raise ValueError(f"{platform}: invalid version or build")
  return builds


def resolve_groups(app_id, names):
  """Match names exactly, among external groups only, before waiting for Apple."""
  available = resources(asc_json("testflight", "groups", "list", "--app", app_id, "--external"))
  identifiers = []
  for name in names:
    matches = [
      group["id"]
      for group in available
      if group["attributes"].get("name") == name and not group["attributes"].get("isInternalGroup")
    ]
    if len(matches) != 1:
      raise ValueError(f"Expected exactly one external TestFlight group named '{name}'; found {len(matches)}")
    identifiers += matches
  return identifiers


def list_builds(app_id, platform, version, *filters):
  return asc_json(
    "builds", "list", "--app", app_id, "--platform", PLATFORMS[platform], "--version", version, *filters
  )


def read_build(app_id, platform, selection):
  """Return the uploaded build with its beta detail, or None until Apple lists it."""
  response = list_builds(
    app_id, platform, selection["version"],
    "--build-number", selection["build"], "--processing-state", "all", "--include", "buildBetaDetail",
  )
  builds = resources(response)
  if not builds:
    return None
  if len(builds) != 1 or builds[0]["attributes"].get("version") != selection["build"]:
    raise ValueError(f"{platform}: expected exactly one build {selection['build']} in version {selection['version']}")
  details = [
    item["attributes"] for item in response.get("included") or [] if item.get("type") == "buildBetaDetails"
  ]
  return builds[0], (details[0] if len(details) == 1 else {})


def wait_until_processed(app_id, platform, selection, deadline):
  while True:
    found = read_build(app_id, platform, selection)
    progress = "not listed yet"
    if found:
      build, detail = found
      processing = build["attributes"].get("processingState")
      external = detail.get("externalBuildState")
      progress = f"{processing}, external {external}"
      if processing in ("FAILED", "INVALID"):
        raise ValueError(f"{platform}: Apple could not process the build ({processing}); upload a new one")
      # TestFlight can lag behind processing, and keep asking for the encryption
      # answer that the build already carries.
      settling = external in (None, "PROCESSING") or (
        external == "MISSING_EXPORT_COMPLIANCE" and build["attributes"].get("usesNonExemptEncryption") is False
      )
      if processing == "VALID" and not settling:
        return build["id"], detail
    if time.monotonic() >= deadline:
      raise ValueError(f"{platform}: Apple has not finished processing the build ({progress}); distribute it later")
    print(f"{platform}: waiting for Apple ({progress})", flush=True)
    time.sleep(POLL_SECONDS)


def distribute_build(app_id, platform, selection, group_ids, deadline, dry_run):
  build_id, detail = wait_until_processed(app_id, platform, selection, deadline)
  state = detail["externalBuildState"]
  membership = asc_json("testflight", "groups", "list", "--build-id", build_id, "--external")
  assigned = {group["id"] for group in membership["groups"]}
  missing = [identifier for identifier in group_ids if identifier not in assigned]

  if state in IN_REVIEW:
    if missing:
      raise ValueError(f"{platform}: groups cannot be added during beta review; distribute it again afterwards")
    return "already waiting for Apple's beta review"
  if state not in ASSIGNABLE:
    raise ValueError(f"{platform}: Apple does not allow external testing of this build ({state})")
  if state != NEEDS_REVIEW and not missing:
    return "already available to the external groups"
  if state == NEEDS_REVIEW:
    # Apple reviews one build of a version at a time and rejects other submissions.
    others = resources(
      list_builds(app_id, platform, selection["version"], "--beta-review-state", "WAITING_FOR_REVIEW,IN_REVIEW")
    )
    if others:
      number = others[0]["attributes"].get("version")
      return f"NOT DISTRIBUTED: build {number} of the same version is still in beta review"
  if dry_run:
    return "would be submitted for beta review and distributed" if state == NEEDS_REVIEW else "would be distributed"

  submit = ["--submit", "--confirm"] if state == NEEDS_REVIEW else []
  try:
    asc_json("builds", "add-groups", "--build-id", build_id, "--group", ",".join(group_ids), *submit)
  except ValueError as error:
    raise ValueError(
      f"{platform}: {error}. The groups may already be attached. Check the app's TestFlight Test Information "
      "(beta description, feedback email, review contact), then distribute the build again"
    ) from error
  notify = "on" if detail.get("autoNotifyEnabled") else "off"
  outcome = "submitted for beta review; available once Apple approves it" if submit else "available to the external groups"
  return f"{outcome} (automatic tester notification: {notify})"


def report(line, warning=False):
  print(line, flush=True)
  if os.environ.get("GITHUB_ACTIONS") == "true":
    if warning:
      print(f"::warning::{line}", flush=True)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as summary:
      summary.write(f"- {line}\n")


def main():
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument("app", help="Catalog name or scheme")
  parser.add_argument("--builds", required=True, help='JSON such as {"iOS": {"version": "1.2", "build": "34"}}')
  parser.add_argument("--timeout-minutes", type=int, default=60, help="Limit for Apple's processing of all builds")
  parser.add_argument("--dry-run", action="store_true", help="Check everything without changing App Store Connect")
  args = parser.parse_args()
  failed = False
  try:
    catalog = json.loads((ROOT / ".mise/appstore-apps.json").read_text())
    app = next((app for app in catalog["apps"] if args.app in (app["name"], app["scheme"])), None)
    if app is None:
      raise ValueError(f"Unknown app '{args.app}'")
    builds = parse_builds(app, args.builds)
    names = configured_groups(app)
    if not names:
      report(f"{app['name']}: no external TestFlight group is configured; nothing was distributed")
      return 0
    app_id = resolve_app(app["bundle_id"])
    group_ids = resolve_groups(app_id, names)
    deadline = time.monotonic() + args.timeout_minutes * 60
    for platform, selection in builds.items():
      label = f"{app['name']} {platform} {selection['version']} ({selection['build']})"
      try:
        outcome = distribute_build(app_id, platform, selection, group_ids, deadline, args.dry_run)
        report(f"{label}: {outcome}", warning=outcome.startswith("NOT DISTRIBUTED"))
      except ValueError as error:
        # A platform that Apple rejects must not hold back the other one.
        print(f"error: {label}: {error}", file=sys.stderr)
        failed = True
  except (ValueError, OSError, KeyError, TypeError) as error:
    print(f"error: {error}", file=sys.stderr)
    return 1
  return int(failed)


if __name__ == "__main__":
  sys.exit(main())
