"""Exercise the deploy CLI without contacting Apple or invoking a real build."""

import json
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[3]
PRIVATE_KEY = "-----BEGIN PRIVATE KEY-----\nfixture-only\n-----END PRIVATE KEY-----"
CREDENTIALS = {
    "MUAPPS_ASC_KEY_ID": "TESTKEY123",
    "MUAPPS_ASC_ISSUER_ID": "12345678-1234-1234-1234-123456789abc",
    "MUAPPS_ASC_PRIVATE_KEY": PRIVATE_KEY,
}
MOCK = r'''#!/usr/bin/env python3
import json, os, pathlib, stat, sys
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
root = pathlib.Path(os.environ["FIXTURE_ROOT"])
with (root / "calls.jsonl").open("a") as f:
    f.write(json.dumps([name, args]) + "\n")
if name == "git":
    if args == ["rev-parse", "--show-toplevel"]: print(root)
    elif args == ["status", "--porcelain=v1"]: print(os.environ.get("FIXTURE_DIRTY", ""))
    elif args == ["rev-parse", "--short", "HEAD"]: print("fixture")
elif name == "op":
    print({"op://key": "TESTKEY123", "op://issuer": "12345678-1234-1234-1234-123456789abc",
           "op://private": "-----BEGIN PRIVATE KEY-----\nfixture-only\n-----END PRIVATE KEY-----"}[args[1]])
elif name == "tuist":
    assert "MUAPPS_ASC_PRIVATE_KEY" not in os.environ
    keys = list(pathlib.Path("/private/tmp").glob("MuApps-AppStoreKey.*/AuthKey_TESTKEY123.p8"))
    assert len(keys) == 1
    assert stat.S_IMODE(keys[0].stat().st_mode) == 0o600
    assert stat.S_IMODE(keys[0].parent.stat().st_mode) == 0o700
    (root / "key-path").write_text(str(keys[0]))
    if args == ["generate", "--no-open"]:
        assert os.environ["TUIST_TINYCURVE_INCLUDE_REVEAL"] == "false"
    if os.environ.get("FIXTURE_FAIL") == "tuist": sys.exit(1)
elif name == "xcodebuild":
    assert "MUAPPS_ASC_PRIVATE_KEY" not in os.environ
    if args == ["-version"]: print("Xcode 26.6\nBuild version fixture")
    elif "-showBuildSettings" in args:
        target = args[args.index("-scheme") + 1]
        print(json.dumps([{"target": target, "buildSettings": {"PROJECT_FILE_PATH": "Fixture.xcodeproj", "SDKROOT": "fixture"}}]))
    elif "archive" in args:
        if os.environ.get("FIXTURE_FAIL") == "archive": sys.exit(1)
        target = args[args.index("-scheme") + 1]
        archive = pathlib.Path(args[args.index("-archivePath") + 1])
        (archive / "Products/Applications" / (target + ".app")).mkdir(parents=True)
    elif "-exportArchive" in args:
        key = pathlib.Path(args[args.index("-authenticationKeyPath") + 1])
        assert key.exists()
        if os.environ.get("FIXTURE_FAIL") == "export": sys.exit(1)
elif name == "xcbeautify":
    sys.stdout.write(sys.stdin.read())
'''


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
        catalog = json.loads((ROOT / ".mise/appstore-apps.json").read_text())
        (self.root / ".mise/appstore-apps.json").write_text(json.dumps(catalog))
        for app in catalog["apps"]:
            manifest = self.root / app["project_path"]
            manifest.parent.mkdir(parents=True, exist_ok=True)
            manifest.touch()
        for name in ("git", "xcodebuild", "tuist", "xcbeautify", "codesign", "plutil"):
            executable = self.bin / name
            executable.write_text(MOCK)
            executable.chmod(0o755)
        # Real plutil is used for the export-options integration on macOS.
        if sys.platform == "darwin":
            (self.bin / "plutil").unlink()
        self.env = {key: value for key, value in os.environ.items()
                    if not key.startswith(("MUAPPS_", "GITHUB_", "FIXTURE_"))}
        self.env.update(CREDENTIALS, FIXTURE_ROOT=str(self.root),
                        PATH=f"{self.bin}:{os.environ['PATH']}")

    def run_deploy(self, *args):
        result = subprocess.run(["/bin/bash", str(self.script), *args], cwd=self.root,
                                env=self.env, capture_output=True, text=True)
        self.assertNotIn(PRIVATE_KEY, result.stdout + result.stderr)
        return result

    def calls(self):
        path = self.root / "calls.jsonl"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def assert_no_build(self):
        self.assertFalse(any(name == "tuist" or (name == "xcodebuild" and args != ["-version"])
                             for name, args in self.calls()))
        self.assertFalse((self.root / "build").exists())

    def test_environment_dry_run_does_not_use_op_or_build(self):
        result = self.run_deploy("Verse", "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Credential source: environment", result.stdout)
        self.assert_no_build()
        self.assertFalse(any(name == "op" for name, _ in self.calls()))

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
        self.env.update(MUAPPS_ASC_KEY_ID_OP_REF="op://key", MUAPPS_ASC_ISSUER_ID_OP_REF="op://issuer",
                        MUAPPS_ASC_PRIVATE_KEY_OP_REF="op://private", MUAPPS_OP_ACCOUNT="fixture")
        op = self.bin / "op"
        op.write_text(MOCK)
        op.chmod(0o755)
        result = self.run_deploy("Verse", "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Credential source: 1Password", result.stdout)
        self.assertEqual(sum(name == "op" and args[-2:] == ["--account", "fixture"]
                             for name, args in self.calls()), 3)
        self.assert_no_build()

    def test_invalid_credentials_fail_before_build(self):
        for key, invalid in (("MUAPPS_ASC_KEY_ID", "../bad"), ("MUAPPS_ASC_ISSUER_ID", "-" * 36),
                             ("MUAPPS_ASC_PRIVATE_KEY", "base64-is-not-PEM")):
            with self.subTest(key=key):
                self.env[key] = invalid
                result = self.run_deploy("Verse", "--yes")
                self.env[key] = CREDENTIALS[key]
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("unexpected format" if "KEY" not in key else "App Store Connect", result.stderr)
                self.assert_no_build()

    def test_catalog_aliases_and_platform_filter(self):
        for app, platform in (("Verse", "iOS"), ("Journal", "iOS, macOS"),
                              ("Tinycurve", "iOS, macOS"), ("Farg", "iOS"), ("Färg", "iOS"),
                              ("AmbientLight", "iOS")):
            with self.subTest(app=app):
                result = self.run_deploy(app, "--dry-run")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn(f"Platforms: {platform}\n", result.stdout)
        result = self.run_deploy("Tinycurve", "--platform", "macOS", "--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Platforms: macOS\n", result.stdout)
        self.assert_no_build()

    def test_invalid_selection_fails_before_build(self):
        for args in ([], ["all"], ["Verse", "--platform", "macOS"], ["Verse", "--platform", "watchOS"],
                     ["Verse", "--platform"], ["Verse", "--platform=iOS", "--platform=iOS"]):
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
        operations = [(name, args[0]) for name, args in self.calls()
                      if name == "xcodebuild" and args[0] in ("archive", "-exportArchive")]
        self.assertEqual([op for _, op in operations], ["archive", "archive", "-exportArchive", "-exportArchive"])
        key = Path((self.root / "key-path").read_text())
        self.assertFalse(key.parent.exists())
        options = next((self.root / "build").rglob("ExportOptions.plist"))
        self.assertEqual(plistlib.loads(options.read_bytes())["destination"], "upload")

    @unittest.skipUnless(sys.platform == "darwin", "Temporary key and export integration require macOS")
    def test_key_cleanup_on_install_archive_and_export_failure(self):
        for failure in ("tuist", "archive", "export"):
            with self.subTest(failure=failure):
                self.env["FIXTURE_FAIL"] = failure
                result = self.run_deploy("Verse", "--yes")
                self.assertNotEqual(result.returncode, 0)
                key = Path((self.root / "key-path").read_text())
                self.assertFalse(key.parent.exists())


if __name__ == "__main__":
    unittest.main()
