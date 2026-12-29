"""Exercise external TestFlight distribution without contacting Apple."""

import contextlib
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import distribute
import versioning
from test_changed_apps import PushDiffFixture, changed_apps
from test_deploy import CREDENTIALS, PRIVATE_KEY


ROOT = Path(__file__).resolve().parents[3]
CATALOG = {"apps": [
  {"name": "Journal", "scheme": "Tinycurve", "bundle_id": "app.example.journal", "platforms": ["iOS", "macOS"],
   "testflight_external_groups": ["Friends, family"]},
  {"name": "Verse", "scheme": "Verse", "bundle_id": "app.example.verse", "platforms": ["iOS"]},
]}
IOS = {"iOS": {"version": "1.2", "build": "34"}}
BOTH = {**IOS, "macOS": {"version": "1.3", "build": "7"}}


class FakeAppStore:
  """Answer the read commands in the CLI's JSON shapes and record assignments."""

  def __init__(self):
    self.calls = []
    self.groups = [("external-1", "Friends, family", False), ("external-2", "Others", False)]
    self.assigned = []
    self.in_review = []
    self.add_error = None
    # Successive reads of each build; the last one repeats.
    self.reads = {platform: [self.build("READY_FOR_BETA_SUBMISSION")] for platform in ("IOS", "MAC_OS")}

  @staticmethod
  def build(external, processing="VALID", encryption=False):
    return {"processing": processing, "external": external, "encryption": encryption}

  def __call__(self, *args):
    self.calls.append(args)
    options = {key: value for key, value in zip(args, args[1:]) if key.startswith("--")}
    command = args[:2]
    if command == ("apps", "list"):
      return {"data": [{"id": "123", "attributes": {"bundleId": options["--bundle-id"]}}]}
    if command == ("testflight", "groups"):
      assert "--external" in args
      if "--build-id" in options:
        return {"groups": [{"id": identifier} for identifier in self.assigned]}
      return {"data": [
        {"id": identifier, "attributes": {"name": name, "isInternalGroup": internal}}
        for identifier, name, internal in self.groups
      ]}
    if command == ("builds", "list"):
      if "--beta-review-state" in options:
        return {"data": [{"id": number, "attributes": {"version": number}} for number in self.in_review]}
      platform = options["--platform"]
      reads = self.reads[platform]
      state = reads.pop(0) if len(reads) > 1 else reads[0]
      if state is None:
        return {"data": []}
      return {
        "data": [{"id": "build-" + platform, "attributes": {
          "version": options["--build-number"], "processingState": state["processing"],
          "usesNonExemptEncryption": state["encryption"],
        }}],
        "included": [{"type": "buildBetaDetails", "attributes": {
          "externalBuildState": state["external"], "autoNotifyEnabled": True,
        }}],
      }
    if command == ("builds", "add-groups"):
      if self.add_error:
        raise ValueError(self.add_error)
      return {"action": "added"}
    raise AssertionError(f"Unexpected ASC command: {args}")

  @property
  def additions(self):
    return [args[2:] for args in self.calls if args[:2] == ("builds", "add-groups")]


class DistributionTests(unittest.TestCase):
  def setUp(self):
    directory = tempfile.TemporaryDirectory(prefix="MuApps-distribute-test-")
    self.addCleanup(directory.cleanup)
    self.root = Path(directory.name)
    (self.root / ".mise").mkdir()
    self.catalog = json.loads(json.dumps(CATALOG))
    self.store = FakeAppStore()
    self.sleeps = []

  def run_main(self, app="Journal", builds=IOS, *args):
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps(self.catalog))
    output, errors = io.StringIO(), io.StringIO()
    environment = {key: value for key, value in os.environ.items() if not key.startswith("GITHUB_")}
    environment.update(getattr(self, "environment", {}))
    with (
      patch.object(distribute, "ROOT", self.root),
      patch.object(distribute, "asc_json", self.store),
      patch.object(versioning, "asc_json", self.store),
      patch.object(distribute.time, "sleep", self.sleeps.append),
      patch.dict(os.environ, environment, clear=True),
      patch("sys.argv", ["distribute.py", app, "--builds", json.dumps(builds), *args]),
      contextlib.redirect_stdout(output), contextlib.redirect_stderr(errors),
    ):
      status = distribute.main()
    return status, output.getvalue(), errors.getvalue()

  def test_app_without_a_group_never_contacts_apple(self):
    for app in ("Verse", "Journal"):
      with self.subTest(app=app):
        self.catalog["apps"][0]["testflight_external_groups"] = []
        status, output, _ = self.run_main(app)
        self.assertEqual(status, 0)
        self.assertIn("nothing was distributed", output)
        self.assertEqual(self.store.calls, [])

  def test_first_build_of_a_version_is_assigned_and_submitted(self):
    status, output, errors = self.run_main("Tinycurve", BOTH)
    self.assertEqual(status, 0, errors)
    self.assertEqual(self.store.additions, [
      ("--build-id", "build-IOS", "--group", "external-1", "--submit", "--confirm"),
      ("--build-id", "build-MAC_OS", "--group", "external-1", "--submit", "--confirm"),
    ])
    self.assertIn("submitted for beta review", output)
    self.assertIn("notification: on", output)

  def test_approved_build_is_assigned_without_another_submission(self):
    for state in ("BETA_APPROVED", "READY_FOR_BETA_TESTING", "READY_FOR_TESTING", "IN_BETA_TESTING"):
      with self.subTest(state=state):
        self.store = FakeAppStore()
        self.store.reads["IOS"] = [self.store.build(state)]
        self.assertEqual(self.run_main()[0], 0)
        self.assertEqual(self.store.additions, [("--build-id", "build-IOS", "--group", "external-1")])

  def test_repeating_a_finished_distribution_changes_nothing(self):
    for state in ("IN_BETA_TESTING", "WAITING_FOR_BETA_REVIEW", "IN_BETA_REVIEW"):
      with self.subTest(state=state):
        self.store = FakeAppStore()
        self.store.assigned = ["external-1"]
        self.store.reads["IOS"] = [self.store.build(state)]
        status, output, _ = self.run_main()
        self.assertEqual(status, 0)
        self.assertIn("already", output)
        self.assertEqual(self.store.additions, [])

  def test_assigned_but_unsubmitted_build_is_submitted_on_retry(self):
    self.store.assigned = ["external-1"]
    self.assertEqual(self.run_main()[0], 0)
    self.assertIn("--submit", self.store.additions[0])

  def test_dry_run_never_changes_app_store_connect(self):
    for state in ("READY_FOR_BETA_SUBMISSION", "BETA_APPROVED"):
      with self.subTest(state=state):
        self.store = FakeAppStore()
        self.store.reads["IOS"] = [self.store.build(state)]
        status, output, _ = self.run_main("Journal", IOS, "--dry-run")
        self.assertEqual(status, 0)
        self.assertIn("would be", output)
        self.assertEqual(self.store.additions, [])

  def test_build_waits_while_another_build_of_the_version_is_in_review(self):
    summary = self.root / "summary"
    self.environment = {"GITHUB_ACTIONS": "true", "GITHUB_STEP_SUMMARY": str(summary)}
    self.store.in_review = ["33"]
    status, output, _ = self.run_main()
    self.assertEqual(status, 0)
    self.assertEqual(self.store.additions, [])
    self.assertIn("::warning::Journal iOS 1.2 (34): NOT DISTRIBUTED: build 33", output)
    self.assertIn("NOT DISTRIBUTED", summary.read_text())

  def test_waits_for_listing_processing_and_lagging_beta_state(self):
    self.store.reads["IOS"] = [
      None,
      self.store.build(None, processing="PROCESSING"),
      self.store.build("PROCESSING"),
      self.store.build("MISSING_EXPORT_COMPLIANCE"),
      self.store.build("READY_FOR_BETA_SUBMISSION"),
    ]
    self.assertEqual(self.run_main()[0], 0)
    self.assertEqual(self.sleeps, [distribute.POLL_SECONDS] * 4)
    self.assertEqual(len(self.store.additions), 1)

  def test_processing_that_never_finishes_fails_without_distributing(self):
    self.store.reads["IOS"] = [self.store.build(None, processing="PROCESSING")]
    status, _, errors = self.run_main("Journal", IOS, "--timeout-minutes", "0")
    self.assertEqual(status, 1)
    self.assertIn("has not finished processing", errors)
    self.assertEqual(self.store.additions, [])

  def test_unusable_builds_are_not_distributed(self):
    build = self.store.build
    for state in (
      build(None, processing="FAILED"), build(None, processing="INVALID"),
      build("MISSING_EXPORT_COMPLIANCE", encryption=None), build("BETA_REJECTED"), build("EXPIRED"),
      build("NOT_APPLICABLE"), build("SOMETHING_NEW"), build("WAITING_FOR_BETA_REVIEW"),
    ):
      with self.subTest(state=state):
        self.store = FakeAppStore()
        self.store.reads["IOS"] = [state]
        self.assertEqual(self.run_main()[0], 1)
        self.assertEqual(self.store.additions, [])

  def test_one_rejected_platform_does_not_hold_back_the_other(self):
    self.store.reads["IOS"] = [self.store.build(None, processing="FAILED")]
    status, output, errors = self.run_main("Journal", BOTH)
    self.assertEqual(status, 1)
    self.assertIn("Journal iOS 1.2 (34)", errors)
    self.assertIn("Journal macOS 1.3 (7): submitted", output)

  def test_group_must_match_exactly_one_external_group(self):
    for groups in (
      [], [("x", "friends, family", False)], [("x", "Friends, family", True)],
      [("x", "Friends, family", False), ("y", "Friends, family", False)],
    ):
      with self.subTest(groups=groups):
        self.store = FakeAppStore()
        self.store.groups = groups
        status, _, errors = self.run_main()
        self.assertEqual(status, 1)
        self.assertIn("exactly one external TestFlight group", errors)
        self.assertFalse(any(call[:1] == ("builds",) for call in self.store.calls))

  def test_invalid_configuration_and_builds_fail_before_contacting_apple(self):
    for groups in ("Friends", [""], [" Friends"], ["A", "A"], [1]):
      with self.subTest(groups=groups):
        self.catalog["apps"][0]["testflight_external_groups"] = groups
        self.assertEqual(self.run_main()[0], 1)
    self.catalog = json.loads(json.dumps(CATALOG))
    for app, builds in (
      ("Unknown", IOS), ("Verse", BOTH), ("Journal", {}), ("Journal", []),
      ("Journal", {"iOS": {"version": "1.2"}}), ("Journal", {"iOS": {"version": "1.2", "build": "--latest"}}),
    ):
      with self.subTest(app=app, builds=builds):
        self.assertEqual(self.run_main(app, builds)[0], 1)
    self.assertEqual(self.store.calls, [])

  def test_failed_assignment_explains_how_to_retry(self):
    self.store.add_error = "asc builds add-groups failed (exit 1); check API access"
    status, _, errors = self.run_main()
    self.assertEqual(status, 1)
    self.assertIn("Test Information", errors)

  def test_repository_catalog_is_valid(self):
    for app in json.loads((ROOT / ".mise/appstore-apps.json").read_text())["apps"]:
      with self.subTest(app=app["name"]):
        distribute.configured_groups(app)


class CredentialTests(unittest.TestCase):
  def test_key_is_private_isolated_and_removed_and_diagnostics_are_hidden(self):
    with tempfile.TemporaryDirectory(prefix="MuApps-distribute-test-") as directory:
      root = Path(directory)
      tools = root / ".mise/tools/deploy"
      tools.mkdir(parents=True)
      for name in ("distribute.sh", "distribute.py", "versioning.py", "credentials.sh"):
        shutil.copy(ROOT / ".mise/tools/deploy" / name, tools)
      (root / ".mise/appstore-apps.json").write_text(json.dumps(CATALOG))
      asc = root / "bin/asc"
      asc.parent.mkdir()
      asc.write_text(f"""#!/bin/bash
set -eu
test "$ASC_KEY_ID" = "{CREDENTIALS['MUAPPS_ASC_KEY_ID']}"
test -z "${{MUAPPS_ASC_PRIVATE_KEY:-}}${{ASC_PROFILE:-}}"
grep -q fixture-only "$ASC_PRIVATE_KEY_PATH"
find "$ASC_PRIVATE_KEY_PATH" -perm 600 | grep -q .
printf '%s' "$ASC_PRIVATE_KEY_PATH" > "{root}/key-path"
echo 'fixture-only secret diagnostic' >&2
exit 1
""")
      asc.chmod(0o755)
      environment = {key: value for key, value in os.environ.items() if not key.startswith(("GITHUB_", "MUAPPS_"))}
      environment.update(CREDENTIALS, ASC_PROFILE="personal", PATH=f"{asc.parent}:{os.environ['PATH']}")
      result = subprocess.run(
        ["bash", str(tools / "distribute.sh"), "Journal", "--builds", json.dumps(IOS)],
        env=environment, capture_output=True, text=True,
      )
      self.assertEqual(result.returncode, 1)
      self.assertIn("asc apps list failed", result.stderr)
      self.assertNotIn("fixture-only", result.stdout + result.stderr)
      key = Path((root / "key-path").read_text())
      self.assertFalse(key.parent.exists())
      self.assertIn("fixture-only", PRIVATE_KEY)


class DistributionWorkflowTests(PushDiffFixture):
  def script_arguments(self, **variables):
    helper = self.root / ".mise/tools/deploy/distribute.sh"
    helper.write_text("#!/bin/bash\nprintf '%s\\n' \"$@\"\n")
    result, _ = self.run_workflow_step("distribute-testflight.yml", "Distribute to external groups", **variables)
    self.assertEqual(result.returncode, 0, result.stderr)
    return result.stdout.splitlines()

  def test_uploaded_builds_are_passed_on_from_the_version_plan(self):
    plan = {"app_id": "123", "bundle_id": "app.example", "platforms": {
      platform: {**selection, "version_id": "id"} for platform, selection in BOTH.items()
    }}
    target = self.root / "build/appstoreconnect/run-1/version-plan.json"
    target.parent.mkdir(parents=True)
    target.write_text(json.dumps(plan))
    result, output = self.run_workflow_step("deploy-appstoreconnect.yml", "Record uploaded builds")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(json.loads(output.removeprefix("builds=")), BOTH)

    shutil.copytree(target.parent, target.parent.with_name("run-2"))
    result, output = self.run_workflow_step("deploy-appstoreconnect.yml", "Record uploaded builds")
    self.assertNotEqual(result.returncode, 0)
    self.assertEqual(output, "")

  def test_only_configured_apps_continue(self):
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps(CATALOG))
    for app, enabled in (("Journal", "true"), ("Verse", "false"), ("Unknown", "false")):
      with self.subTest(app=app):
        result, output = self.run_workflow_step(
          "distribute-testflight.yml", "Check for external groups",
          APP=app, GITHUB_STEP_SUMMARY=str(self.root / "summary"),
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output, f"enabled={enabled}\n")

  def test_automatic_and_manual_runs_reach_the_script(self):
    builds = json.dumps(IOS)
    self.assertEqual(
      self.script_arguments(APP="Färg", BUILDS=builds, PLATFORM="", VERSION="", BUILD="", DRY_RUN="false"),
      ["Färg", "--builds", builds],
    )
    arguments = self.script_arguments(APP="Verse", BUILDS="", PLATFORM="iOS", VERSION="1.2", BUILD="34", DRY_RUN="true")
    self.assertEqual(arguments[0], "Verse")
    self.assertEqual(json.loads(arguments[2]), IOS)
    self.assertEqual(arguments[3:], ["--dry-run"])

  def test_only_successful_uploads_from_main_are_distributed(self):
    workflow = (ROOT / ".github/workflows/deploy-appstoreconnect.yml").read_text()
    job = workflow.split("\n  distribute:\n", 1)[1]
    self.assertIn("    needs: deploy\n", job)
    self.assertIn("    if: github.ref == 'refs/heads/main' && needs.deploy.outputs.builds != ''\n", job)

  def test_distribution_tooling_changes_do_not_upload_any_app(self):
    catalog = json.loads((ROOT / ".mise/appstore-apps.json").read_text())
    self.assertEqual(changed_apps.select_apps(catalog, [
      ".github/workflows/distribute-testflight.yml", ".mise/tools/deploy/distribute.py", ".mise/appstore-apps.json",
    ]), [])


if __name__ == "__main__":
  unittest.main()
