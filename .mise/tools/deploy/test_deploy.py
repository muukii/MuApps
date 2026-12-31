"""Exercise the deploy CLI without contacting Apple or invoking a real build."""

import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest


ROOT = Path(__file__).resolve().parents[3]
PRIVATE_KEY = "-----BEGIN PRIVATE KEY-----\nfixture-only\n-----END PRIVATE KEY-----"
CREDENTIALS = {
  "MUAPPS_ASC_KEY_ID": "TESTKEY123",
  "MUAPPS_ASC_ISSUER_ID": "12345678-1234-1234-1234-123456789abc",
  "MUAPPS_ASC_PRIVATE_KEY": PRIVATE_KEY,
}
MOCK = r"""#!/usr/bin/env python3
import json, os, pathlib, plistlib, stat, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
root = pathlib.Path(os.environ["FIXTURE_ROOT"])
with (root / "calls.jsonl").open("a") as f:
  f.write(json.dumps([name, args]) + "\n")
if name == "git":
  if args == ["rev-parse", "--show-toplevel"]: print(root)
  elif "status" in args: print(os.environ.get("FIXTURE_DIRTY", ""))
  elif args == ["rev-parse", "--short", "HEAD"]: print("fixture")
elif name == "op":
  print({"op://key": "TESTKEY123", "op://issuer": "12345678-1234-1234-1234-123456789abc",
     "op://private": "-----BEGIN PRIVATE KEY-----\nfixture-only\n-----END PRIVATE KEY-----"}[args[1]])
elif name == "asc":
  assert os.environ["ASC_KEY_ID"] == "TESTKEY123"
  assert os.environ["ASC_ISSUER_ID"] == "12345678-1234-1234-1234-123456789abc"
  assert os.environ["ASC_KEY_TYPE"] == "team"
  assert os.environ["ASC_BYPASS_KEYCHAIN"] == "1"
  assert "ASC_BEARER_TOKEN" not in os.environ and "ASC_PROFILE" not in os.environ
  assert "MUAPPS_ASC_PRIVATE_KEY" not in os.environ
  key = pathlib.Path(os.environ["ASC_PRIVATE_KEY_PATH"])
  assert stat.S_IMODE(key.stat().st_mode) == 0o600
  assert stat.S_IMODE(key.parent.stat().st_mode) == 0o700
  assert pathlib.Path(os.environ["ASC_CONFIG_PATH"]).parent == key.parent
  assert not pathlib.Path(os.environ["ASC_CONFIG_PATH"]).exists()
  (root / "key-path").write_text(str(key))
  assert args[-2:] == ["--output", "json"]
  if os.environ.get("FIXTURE_FAIL") == "asc":
    print("fixture-only secret diagnostic", file=sys.stderr)
    sys.exit(1)
  responses = json.loads((root / "asc-responses.json").read_text())
  platform = args[args.index("--platform") + 1] if "--platform" in args else None
  if args[:2] == ["apps", "list"]:
    assert "--paginate" in args
    bundle = args[args.index("--bundle-id") + 1]
    response = responses.get("apps", {"data": [{"id": "123456789", "attributes": {"bundleId": bundle}}]})
  elif args[:2] == ["versions", "list"]:
    assert args[args.index("--app") + 1] == "123456789"
    assert "--state" not in args
    assert "--paginate" in args
    response = responses["versions_" + platform]
    marker = root / ("listed-" + platform)
    if marker.exists() and os.environ.get("FIXTURE_PRECREATE_CHANGED"):
      response = {"data": []}
    marker.touch()
    if (root / "archived").exists():
      change = os.environ.get("FIXTURE_ASC_CHANGED")
      if change == "version": response["data"][0]["attributes"]["versionString"] = "99.0"
      if change == "state": response["data"][0]["attributes"]["appStoreState"] = "IN_REVIEW"
  elif args[:2] == ["versions", "create"]:
    assert args[args.index("--app") + 1] == "123456789"
    assert args[args.index("--release-type") + 1] == "MANUAL"
    assert not (root / "archived").exists()
    if os.environ.get("FIXTURE_FAIL") == "create":
      print("fixture-only secret diagnostic", file=sys.stderr)
      sys.exit(1)
    version = args[args.index("--version") + 1]
    response = {"data": {"id": "created-" + platform, "attributes": {
      "versionString": version, "platform": platform, "appStoreState": "PREPARE_FOR_SUBMISSION"}}}
    if os.environ.get("FIXTURE_CREATE_CHANGED") == "version":
      response["data"]["attributes"]["versionString"] = "99.0"
    if os.environ.get("FIXTURE_CREATE_CHANGED") != "missing":
      responses["versions_" + platform]["data"].append(response["data"])
    if os.environ.get("FIXTURE_CREATE_CHANGED") == "build":
      responses["build_" + platform]["nextBuildNumber"] = "99"
    (root / "asc-responses.json").write_text(json.dumps(responses))
  elif args[:2] == ["builds", "next-build-number"]:
    assert args[args.index("--app") + 1] == "123456789"
    assert "--version" not in args and "--exclude-expired" not in args
    response = responses["build_" + platform]
    if (root / "archived").exists() and os.environ.get("FIXTURE_ASC_CHANGED") == "build":
      response["nextBuildNumber"] = "99"
  else:
    raise AssertionError("Unexpected ASC command")
  print(response if isinstance(response, str) else json.dumps(response))
elif name == "tuist":
  assert "MUAPPS_ASC_PRIVATE_KEY" not in os.environ
  keys = list(pathlib.Path("/private/tmp").glob("MuApps-AppStoreKey.*/AuthKey_TESTKEY123.p8"))
  assert len(keys) == 1
  assert stat.S_IMODE(keys[0].stat().st_mode) == 0o600
  assert stat.S_IMODE(keys[0].parent.stat().st_mode) == 0o700
  (root / "key-path").write_text(str(keys[0]))
  if args == ["generate", "--no-open"]:
    assert os.environ["TUIST_INCLUDE_LOOKINSIDE"] == "false"
    assert os.environ["TUIST_TINYCURVE_INCLUDE_REVEAL"] == "false"
  if os.environ.get("FIXTURE_FAIL") == "tuist": sys.exit(1)
elif name == "xcodebuild":
  assert "MUAPPS_ASC_PRIVATE_KEY" not in os.environ
  if args == ["-version"]: print("Xcode 27.2\nBuild version fixture")
  elif "-showBuildSettings" in args:
    target = args[args.index("-scheme") + 1]
    print(json.dumps([{"target": target, "buildSettings": {"PROJECT_FILE_PATH": "Fixture.xcodeproj", "SDKROOT": "fixture"}}]))
  elif "archive" in args:
    if os.environ.get("FIXTURE_FAIL") == "archive": sys.exit(1)
    target = args[args.index("-scheme") + 1]
    archive = pathlib.Path(args[args.index("-archivePath") + 1])
    catalog = json.loads((root / ".mise/appstore-apps.json").read_text())
    bundle = next(app["bundle_id"] for app in catalog["apps"] if app["scheme"] == target)
    version = next(arg.split("=", 1)[1] for arg in args if arg.startswith("MARKETING_VERSION="))
    build = next(arg.split("=", 1)[1] for arg in args if arg.startswith("CURRENT_PROJECT_VERSION="))
    product = archive / "Products/Applications" / (target + ".app")
    contents = product / "Contents" if args[args.index("-destination") + 1].endswith("macOS") else product
    extension = contents / "PlugIns/FixtureWidget.appex"
    for info_root, identifier, kind in ((contents, bundle, "app"), (extension, bundle + ".widget", "extension")):
      info_root.mkdir(parents=True)
      values = {"CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "CFBundleVersion": build}
      if os.environ.get("FIXTURE_WRONG_VERSION") == kind: values["CFBundleVersion"] = "0"
      if os.environ.get("FIXTURE_WRONG_VERSION") == "bundle": values["CFBundleIdentifier"] = "wrong.bundle"
      (info_root / "Info.plist").write_bytes(plistlib.dumps(values))
    (root / "archived").touch()
  elif "-exportArchive" in args:
    key = pathlib.Path(args[args.index("-authenticationKeyPath") + 1])
    assert key.exists()
    if os.environ.get("FIXTURE_FAIL") == "export": sys.exit(1)
elif name == "xcbeautify":
  sys.stdout.write(sys.stdin.read())
"""


class DeployTests(unittest.TestCase):
  def setUp(self):
    self.temp = tempfile.TemporaryDirectory(prefix="MuApps-deploy-test-")
    self.addCleanup(self.temp.cleanup)
    self.root = Path(self.temp.name)
    self.bin = self.root / "bin"
    self.bin.mkdir()
    self.script = self.root / "deploy"
    shutil.copy(ROOT / ".mise/tasks/deploy", self.script)
    (self.root / ".mise").mkdir()
    helper = self.root / ".mise/tools/deploy/versioning.py"
    helper.parent.mkdir(parents=True)
    shutil.copy(ROOT / ".mise/tools/deploy/versioning.py", helper)
    shutil.copy(ROOT / ".mise/tools/deploy/archive.sh", helper.parent)
    shutil.copy(ROOT / ".mise/tools/deploy/credentials.sh", helper.parent)
    shutil.copy(ROOT / ".mise/tools/deploy/worktree-status.sh", helper.parent)
    catalog = json.loads((ROOT / ".mise/appstore-apps.json").read_text())
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps(catalog))
    for app in catalog["apps"]:
      manifest = self.root / app["project_path"]
      manifest.parent.mkdir(parents=True, exist_ok=True)
      manifest.touch()
    for name in ("git", "xcodebuild", "tuist", "xcbeautify", "codesign", "plutil", "asc"):
      executable = self.bin / name
      executable.write_text(MOCK)
      executable.chmod(0o755)
    # Real plutil is used for the export-options integration on macOS.
    if sys.platform == "darwin":
      (self.bin / "plutil").unlink()
    self.env = {
      key: value
      for key, value in os.environ.items()
      if not key.startswith(("MUAPPS_", "GITHUB_", "FIXTURE_"))
    }
    self.env.update(CREDENTIALS, FIXTURE_ROOT=str(self.root), PATH=f"{self.bin}:{os.environ['PATH']}")
    self.responses = {}
    for platform, version, build in (
      ("IOS", "7.8.9", "42"), ("MAC_OS", "8.2.0", "81"), ("TV_OS", "3.0", "5")
    ):
      self.responses["versions_" + platform] = {
        "data": [
          {
            "id": "version-" + platform,
            "attributes": {
              "versionString": version,
              "platform": platform,
              "appStoreState": "PREPARE_FOR_SUBMISSION",
            },
          }
        ]
      }
      self.responses["build_" + platform] = {"nextBuildNumber": build}

  def write_responses(self):
    (self.root / "asc-responses.json").write_text(json.dumps(self.responses))

  def run_deploy(self, *args):
    self.write_responses()
    result = subprocess.run(
      ["/bin/bash", str(self.script), *args], cwd=self.root, env=self.env, capture_output=True, text=True
    )
    self.assertNotIn("fixture-only", result.stdout + result.stderr)
    if (self.root / "key-path").exists():
      self.assertFalse(Path((self.root / "key-path").read_text()).parent.exists())
    return result

  def calls(self):
    path = self.root / "calls.jsonl"
    return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

  def assert_no_build(self):
    self.assertFalse(
      any(name == "tuist" or (name == "xcodebuild" and args != ["-version"]) for name, args in self.calls())
    )
    self.assertFalse((self.root / "build").exists())

  def test_environment_dry_run_does_not_use_op_or_build(self):
    self.env.update(
      ASC_BEARER_TOKEN="unrelated-token",
      ASC_PROFILE="other-account",
      ASC_CONFIG_PATH="/should/not/be/read",
      ASC_KEY_TYPE="individual",
      ASC_KEY_ID="OTHERKEY00",
      ASC_ISSUER_ID="other-issuer",
      ASC_BYPASS_KEYCHAIN="0",
    )
    result = self.run_deploy("Verse", "--dry-run")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertIn("Credential source: environment", result.stdout)
    self.assertIn("iOS: version 7.8.9, build 42", result.stdout)
    self.assertIn("macOS: version 8.2.0, build 81", result.stdout)
    self.assert_no_build()
    self.assertFalse(any(name == "op" for name, _ in self.calls()))
    self.assertEqual(
      [args[:2] for name, args in self.calls() if name == "asc"],
      [["apps", "list"]] + [["versions", "list"], ["builds", "next-build-number"]] * 2,
    )

  def test_missing_version_dry_run_is_read_only(self):
    self.responses["versions_MAC_OS"] = {"data": []}
    result = self.run_deploy("Journal", "--dry-run")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertIn("iOS: version 7.8.9, build 42", result.stdout)
    self.assertIn("macOS: version 1.0.0, build 81", result.stdout)
    self.assertIn("macOS: will create App Store Connect version 1.0.0", result.stdout)
    self.assertFalse(any(name == "asc" and args[:2] == ["versions", "create"] for name, args in self.calls()))
    self.assert_no_build()

  def set_history(self, platform, versions):
    self.responses["versions_" + platform] = {
      "data": [
        {
          "id": "old-" + version,
          "attributes": {"versionString": version, "platform": platform, "appStoreState": "READY_FOR_SALE"},
        }
        for version in versions
      ]
    }

  def test_next_version_uses_numeric_order_and_increments_last_component(self):
    for versions, expected in (
      (["1.9.9", "1.10.2", "1.2.10"], "1.10.3"),
      (["2.9", "2.10"], "2.11"),
      (["9", "10"], "11"),
      (["1.0", "1.0.1"], "1.0.2"),
      (["1", "1.0", "1.0.0"], "1.0.1"),
      ([], "1.0.0"),
    ):
      with self.subTest(versions=versions):
        self.set_history("IOS", versions)
        result = self.run_deploy("Verse", "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"iOS: version {expected}, build 42", result.stdout)
        self.assert_no_build()

  def test_existing_preparing_version_wins_over_historical_versions(self):
    prepared = self.responses["versions_IOS"]["data"][0]
    self.set_history("IOS", ["99.0"])
    self.responses["versions_IOS"]["data"].append(prepared)
    result = self.run_deploy("Verse", "--dry-run")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertIn("iOS: version 7.8.9, build 42", result.stdout)
    self.assertNotIn("will create", result.stdout)

  def test_missing_version_is_created_before_archives_and_reused_for_upload(self):
    self.set_history("IOS", ["7.8.9"])
    result = self.run_deploy("Journal", "--yes")
    self.assertEqual(result.returncode, 0, result.stderr)
    creates = [
      (index, args)
      for index, (name, args) in enumerate(self.calls())
      if name == "asc" and args[:2] == ["versions", "create"]
    ]
    self.assertEqual(len(creates), 1)
    index, args = creates[0]
    self.assertEqual(args[args.index("--platform") + 1], "IOS")
    self.assertEqual(args[args.index("--version") + 1], "7.8.10")
    self.assertLess(index, next(i for i, (name, _) in enumerate(self.calls()) if name == "tuist"))
    plan = json.loads(next((self.root / "build").rglob("version-plan.json")).read_text())
    self.assertEqual(
      plan["platforms"]["iOS"], {
        "version_id": "created-IOS", "version": "7.8.10", "build": "42", "is_upload_only": False
      }
    )
    self.assertEqual(plan["platforms"]["macOS"]["version"], "8.2.0")

  def test_missing_versions_are_created_independently_per_platform(self):
    self.set_history("IOS", ["1.9.9"])
    self.set_history("MAC_OS", ["2.9", "2.10"])
    result = self.run_deploy("Journal", "--yes")
    self.assertEqual(result.returncode, 0, result.stderr)
    creates = [args for name, args in self.calls() if name == "asc" and args[:2] == ["versions", "create"]]
    self.assertEqual(
      {(args[args.index("--platform") + 1], args[args.index("--version") + 1]) for args in creates},
      {("IOS", "1.9.10"), ("MAC_OS", "2.11")},
    )

  def set_next_version(self, name, version):
    path = self.root / ".mise/appstore-apps.json"
    catalog = json.loads(path.read_text())
    for app in catalog["apps"]:
      app.pop("next_version", None)
      if app["name"] == name:
        app["next_version"] = version
    path.write_text(json.dumps(catalog))

  def created_versions(self):
    return [
      args[args.index("--version") + 1]
      for name, args in self.calls()
      if name == "asc" and args[:2] == ["versions", "create"]
    ]

  def test_next_version_is_uploaded_without_creation_while_another_is_in_review(self):
    self.set_next_version("AmbientLight", "3.0")
    self.set_history("IOS", ["1.0", "2.0"])
    self.responses["versions_IOS"]["data"][1]["attributes"]["appStoreState"] = "WAITING_FOR_REVIEW"
    result = self.run_deploy("AmbientLight", "--yes")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertIn("iOS: version 3.0, build 42", result.stdout)
    self.assertIn("will upload 3.0 without creating its version", result.stdout)
    self.assertNotIn("will create", result.stdout)
    self.assertEqual(self.created_versions(), [])
    self.assertTrue(any(name == "xcodebuild" and "-exportArchive" in args for name, args in self.calls()))

  def test_next_version_may_directly_follow_the_one_in_review(self):
    self.set_next_version("AmbientLight", "2.1")
    self.set_history("IOS", ["2.0"])
    self.responses["versions_IOS"]["data"][0]["attributes"]["appStoreState"] = "IN_REVIEW"
    result = self.run_deploy("AmbientLight", "--dry-run")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertIn("will upload 2.1 without creating its version", result.stdout)

  def test_next_version_is_created_once_the_store_allows_it(self):
    self.set_next_version("AmbientLight", "3.0")
    self.set_history("IOS", ["1.0", "2.0"])
    result = self.run_deploy("AmbientLight", "--yes")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(self.created_versions(), ["3.0"])

  def test_reached_next_version_and_preparing_version_leave_the_usual_choice(self):
    self.set_next_version("AmbientLight", "3.0")
    result = self.run_deploy("AmbientLight", "--dry-run")
    self.assertIn("iOS: version 7.8.9, build 42", result.stdout)
    for versions, expected in ((["3.0"], "3.1"), (["3.0.0"], "3.0.1"), (["3.2"], "3.3")):
      with self.subTest(versions=versions):
        self.set_history("IOS", versions)
        result = self.run_deploy("AmbientLight", "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"iOS: will create App Store Connect version {expected}", result.stdout)

  def test_app_without_next_version_still_stops_when_creation_is_refused(self):
    self.set_history("IOS", ["2.0"])
    self.responses["versions_IOS"]["data"][0]["attributes"]["appStoreState"] = "WAITING_FOR_REVIEW"
    self.env["FIXTURE_FAIL"] = "create"
    result = self.run_deploy("Verse", "--yes")
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("asc versions create failed", result.stderr)
    self.assert_no_build()

  def test_invalid_next_version_stops_before_build(self):
    self.set_next_version("AmbientLight", "3.0-beta")
    result = self.run_deploy("AmbientLight", "--yes")
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("next_version is invalid", result.stderr)
    self.assert_no_build()

  def test_version_creation_failure_stops_before_build_and_hides_diagnostics(self):
    self.set_history("IOS", ["1.0"])
    self.env["FIXTURE_FAIL"] = "create"
    result = self.run_deploy("Verse", "--yes")
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("asc versions create failed", result.stderr)
    self.assert_no_build()

  def test_changed_or_missing_created_version_stops_before_build(self):
    for change in ("version", "build", "missing"):
      with self.subTest(change=change):
        self.set_history("IOS", ["1.0"])
        self.env["FIXTURE_CREATE_CHANGED"] = change
        result = self.run_deploy("Verse", "--yes")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("changed during version creation", result.stderr)
        self.assert_no_build()

  def test_changed_plan_before_creation_stops_without_writing(self):
    self.set_history("IOS", ["1.0"])
    self.env["FIXTURE_PRECREATE_CHANGED"] = "1"
    result = self.run_deploy("Verse", "--yes")
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("changed before version creation", result.stderr)
    self.assertFalse(any(name == "asc" and args[:2] == ["versions", "create"] for name, args in self.calls()))
    self.assert_no_build()

  def test_invalid_second_platform_stops_before_creating_first_platform(self):
    self.set_history("IOS", ["1.0"])
    self.responses["build_MAC_OS"] = {"nextBuildNumber": "0"}
    result = self.run_deploy("Journal", "--yes")
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("invalid next build number", result.stderr)
    self.assertFalse(any(name == "asc" and args[:2] == ["versions", "create"] for name, args in self.calls()))
    self.assert_no_build()

  def test_invalid_or_ambiguous_asc_data_stops_before_build(self):
    prepared = self.responses["versions_IOS"]["data"][0]
    cases = [
      ("apps", {"data": []}, "exactly one App Store Connect app"),
      ("apps", {"data": [{"id": "123", "attributes": {"bundleId": "wrong.app"}}]}, "matching the catalog"),
      ("versions_IOS", {"data": [prepared, prepared]}, "found 2"),
      (
        "versions_IOS",
        {"data": [{"attributes": {"platform": "IOS", "appStoreState": "IN_REVIEW"}}]},
        "invalid historical version",
      ),
      (
        "versions_IOS",
        {"data": [{"attributes": {"platform": "MAC_OS", "versionString": "1.0"}}]},
        "unexpected version platform",
      ),
      (
        "versions_IOS",
        {"data": [prepared], "links": {"next": "https://more.invalid"}},
        "incomplete pagination",
      ),
      ("versions_IOS", "malformed JSON", "invalid JSON"),
      ("versions_IOS", [], "unexpected response"),
      ("versions_IOS", {"data": None}, "invalid resource collection"),
      ("build_IOS", {"nextBuildNumber": "0"}, "invalid next build number"),
      ("build_IOS", {"nextBuildNumber": "42; echo unsafe"}, "invalid next build number"),
      ("build_IOS", {"nextBuildNumber": 42}, "invalid next build number"),
    ]
    for key, response, message in cases:
      with self.subTest(key=key, response=response):
        original = self.responses.get(key)
        self.responses[key] = response
        result = self.run_deploy("Verse", "--yes")
        if original is None:
          del self.responses[key]
        else:
          self.responses[key] = original
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(message, result.stderr)
        self.assert_no_build()

  def test_modern_state_and_initial_or_dotted_build_numbers(self):
    attributes = self.responses["versions_IOS"]["data"][0]["attributes"]
    del attributes["appStoreState"]
    attributes["appVersionState"] = "PREPARE_FOR_SUBMISSION"
    for build in ("1", "42.2"):
      with self.subTest(build=build):
        self.responses["build_IOS"] = {"nextBuildNumber": build}
        result = self.run_deploy("Verse", "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"version 7.8.9, build {build}", result.stdout)

  def test_asc_failure_stops_without_leaking_diagnostics(self):
    self.env["FIXTURE_FAIL"] = "asc"
    result = self.run_deploy("Verse", "--yes")
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("asc apps list failed", result.stderr)
    self.assert_no_build()

  def test_partial_credentials_fail_without_fallback(self):
    for key in CREDENTIALS:
      with self.subTest(key=key):
        value = self.env.pop(key)
        result = self.run_deploy("Verse", "--dry-run")
        self.env[key] = value
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(f"Missing {key}", result.stderr)
        self.assert_no_build()

  def test_github_requires_environment_credentials(self):
    for key in CREDENTIALS:
      del self.env[key]
    self.env["GITHUB_ACTIONS"] = "true"
    result = self.run_deploy("Verse", "--dry-run")
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("Missing MUAPPS_ASC_KEY_ID", result.stderr)
    self.assert_no_build()

  def test_local_1password_fallback(self):
    for key in CREDENTIALS:
      del self.env[key]
    self.env.update(
      MUAPPS_ASC_KEY_ID_OP_REF="op://key",
      MUAPPS_ASC_ISSUER_ID_OP_REF="op://issuer",
      MUAPPS_ASC_PRIVATE_KEY_OP_REF="op://private",
      MUAPPS_OP_ACCOUNT="fixture",
    )
    op = self.bin / "op"
    op.write_text(MOCK)
    op.chmod(0o755)
    result = self.run_deploy("Verse", "--dry-run")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertIn("Credential source: 1Password", result.stdout)
    self.assertEqual(
      sum(name == "op" and args[-2:] == ["--account", "fixture"] for name, args in self.calls()), 3
    )
    self.assert_no_build()

  def test_invalid_credentials_fail_before_build(self):
    for key, invalid in (
      ("MUAPPS_ASC_KEY_ID", "../bad"),
      ("MUAPPS_ASC_ISSUER_ID", "-" * 36),
      ("MUAPPS_ASC_PRIVATE_KEY", "base64-is-not-PEM"),
    ):
      with self.subTest(key=key):
        self.env[key] = invalid
        result = self.run_deploy("Verse", "--yes")
        self.env[key] = CREDENTIALS[key]
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("App Store Connect", result.stderr)
        self.assert_no_build()

  def test_catalog_aliases_and_platform_filter(self):
    for app, platform in (
      ("Verse", "iOS, macOS"),
      ("Journal", "iOS, macOS"),
      ("Tinycurve", "iOS, macOS"),
      ("Farg", "iOS"),
      ("Färg", "iOS"),
      ("AmbientLight", "iOS, tvOS"),
    ):
      with self.subTest(app=app):
        result = self.run_deploy(app, "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"Platforms: {platform}\n", result.stdout)
    for app in ("Verse", "Tinycurve"):
      with self.subTest(mac_only=app):
        result = self.run_deploy(app, "--platform", "macOS", "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Platforms: macOS\n", result.stdout)
        self.assertNotIn("iOS: version", result.stdout)
    self.assert_no_build()

  def test_invalid_selection_fails_before_build(self):
    for args in (
      [],
      ["all"],
      ["AmbientLight", "--platform", "macOS"],
      ["Verse", "--platform", "watchOS"],
      ["Verse", "--platform"],
      ["Verse", "--platform=iOS", "--platform=iOS"],
    ):
      with self.subTest(args=args):
        result = self.run_deploy(*args, "--dry-run")
        self.assertNotEqual(result.returncode, 0)
        self.assert_no_build()

  def test_upload_guards_remain_in_effect(self):
    self.env["FIXTURE_DIRTY"] = " M file"
    result = self.run_deploy("Verse", "--yes")
    self.assertIn("worktree is dirty", result.stderr)
    del self.env["FIXTURE_DIRTY"]
    result = self.run_deploy("Verse")
    self.assertIn("interactive terminal or --yes", result.stderr)
    self.assert_no_build()

  @unittest.skipUnless(sys.platform == "darwin", "ExportOptions uses macOS PlistBuddy")
  def test_all_archives_precede_uploads_and_key_is_cleaned(self):
    result = self.run_deploy("Journal", "--yes")
    self.assertEqual(result.returncode, 0, result.stderr)
    operations = [
      (name, args[0])
      for name, args in self.calls()
      if name == "xcodebuild" and args[0] in ("archive", "-exportArchive")
    ]
    self.assertEqual([op for _, op in operations], ["archive", "archive", "-exportArchive", "-exportArchive"])
    key = Path((self.root / "key-path").read_text())
    self.assertFalse(key.parent.exists())
    options = next((self.root / "build").rglob("ExportOptions.plist"))
    self.assertEqual(plistlib.loads(options.read_bytes())["destination"], "upload")
    self.assertFalse(plistlib.loads(options.read_bytes())["manageAppVersionAndBuildNumber"])
    archives = [args for name, args in self.calls() if name == "xcodebuild" and args[0] == "archive"]
    for args, version, build in zip(archives, ("7.8.9", "8.2.0"), ("42", "81")):
      self.assertIn(f"MARKETING_VERSION={version}", args)
      self.assertIn(f"CURRENT_PROJECT_VERSION={build}", args)
    plan = json.loads(next((self.root / "build").rglob("version-plan.json")).read_text())
    self.assertEqual(plan["platforms"]["macOS"]["version"], "8.2.0")

  def test_archive_version_or_bundle_mismatch_prevents_upload(self):
    for wrong in ("app", "extension", "bundle"):
      with self.subTest(wrong=wrong):
        self.env["FIXTURE_WRONG_VERSION"] = wrong
        result = self.run_deploy("Verse", "--yes")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("does not match", result.stderr)
        self.assertFalse(
          any(name == "xcodebuild" and "-exportArchive" in args for name, args in self.calls())
        )

  def test_asc_version_state_or_build_changed_during_archive_prevents_upload(self):
    for change in ("version", "state", "build"):
      with self.subTest(change=change):
        (self.root / "archived").unlink(missing_ok=True)
        self.env["FIXTURE_ASC_CHANGED"] = change
        result = self.run_deploy("Verse", "--yes")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("changed during archiving", result.stderr)
        self.assertFalse(
          any(name == "asc" and args[:2] == ["versions", "create"] for name, args in self.calls())
        )
        self.assertFalse(
          any(name == "xcodebuild" and "-exportArchive" in args for name, args in self.calls())
        )

  @unittest.skipUnless(sys.platform == "darwin", "Temporary key and export integration require macOS")
  def test_key_cleanup_on_install_archive_and_export_failure(self):
    for failure in ("tuist", "archive", "export"):
      with self.subTest(failure=failure):
        self.env["FIXTURE_FAIL"] = failure
        result = self.run_deploy("Verse", "--yes")
        self.assertNotEqual(result.returncode, 0)
        key = Path((self.root / "key-path").read_text())
        self.assertFalse(key.parent.exists())


class WorkflowInvocationTests(unittest.TestCase):
  def test_live_and_dry_runs_reach_deploy_without_package_credentials(self):
    workflow = (ROOT / ".github/workflows/deploy-appstoreconnect.yml").read_text()
    deploy_step = workflow.split("      - name: Validate or deploy\n", 1)[1]
    body = deploy_step.split("        run: |\n", 1)[1]
    script = textwrap.dedent(body.split("\n      - ", 1)[0])
    with tempfile.TemporaryDirectory() as directory:
      mise = Path(directory) / "mise"
      mise.write_text("#!/bin/sh\nprintf '%s\\n' \"$@\"\n")
      mise.chmod(0o755)
      for dry_run, platform, expected in [
        ("false", "all", ["publish", "Verse", "--only", "asc", "--yes"]),
        ("true", "all", ["deploy", "Verse", "--yes", "--dry-run"]),
        ("false", "iOS", ["deploy", "Verse", "--yes", "--platform", "iOS"]),
      ]:
        with self.subTest(dry_run=dry_run):
          result = subprocess.run(["bash", "-c", script], cwd=ROOT, capture_output=True, text=True, env={
            "PATH": f"{directory}:/usr/bin:/bin", "DEPLOY_APP": "Verse",
            "DEPLOY_PLATFORM": platform, "DEPLOY_DRY_RUN": dry_run,
          })
          self.assertEqual(result.returncode, 0, result.stderr)
          self.assertEqual(result.stdout.splitlines(), expected)


if __name__ == "__main__":
  unittest.main()
