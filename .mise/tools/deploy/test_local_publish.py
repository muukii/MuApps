"""Exercise the local publish command using real Git and offline distribution fixtures."""

import json
from pathlib import Path
import subprocess
import tempfile

from test_changed_apps import PushDiffFixture
from test_deploy import CREDENTIALS


class LocalPublishTests(PushDiffFixture):
  extra_files = (".gitignore", ".mise/tools/deploy/publish-plan.jq", ".mise/tools/adhoc/share.sh",
                 ".mise/tasks/publish", ".mise/tools/deploy/credentials.sh",
                 ".mise/tools/deploy/worktree-status.sh", ".mise/tools/adhoc/schemes.json")

  def setUp(self):
    super().setUp()
    scratch = tempfile.TemporaryDirectory()
    self.addCleanup(scratch.cleanup)
    self.log = Path(scratch.name) / "calls"
    self.env = {k: v for k, v in self.env.items() if not k.startswith(("MUAPPS_", "GITHUB_"))}
    self.env.update(CREDENTIALS, CALLS=str(self.log), PATH=f"{scratch.name}:{self.env['PATH']}")
    def script(path, body):
      path.write_text("#!/bin/bash\nset -eu\n" + body)
      path.chmod(0o755)

    script(Path(scratch.name) / "xcodebuild", 'echo "Xcode ${XCODE:-27.2}"\n')
    script(Path(scratch.name) / "tuist", '''
test -z "${MUAPPS_ASC_PRIVATE_KEY:-}"
case "$1" in
  auth) if [[ "${GITHUB_ACTIONS:-}" == true ]]; then test "$2" = login; fi; test "${FAIL_AUTH:-0}" = 0 ;;
  generate)
    test "$TUIST_INCLUDE_LOOKINSIDE" = false
    test "$TUIST_TINYCURVE_INCLUDE_REVEAL" = false ;;
  share)
    test -s "$2" && test "$3 $4" = "--track adhoc"
    echo "share $(basename "$2" .ipa)" >> "$CALLS"
    test "$(basename "$2" .ipa)" != "${FAIL_SHARE:-}"
    if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
      test "$2" = "$RUNNER_TEMP/ota/Farg.ipa" && test "$5" = --json
      echo '{"url":"https://tuist.dev/preview"}'
    fi ;;
esac
''')
    script(self.root / ".mise/tools/deploy/archive.sh", '''
test -z "${MUAPPS_ASC_PRIVATE_KEY:-}"
test "$2 $3" = "iOS Release"
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then test "$5" = CURRENT_PROJECT_VERSION=395.1.2; fi
echo "archive $1" >> "$CALLS"
mkdir "$4/$1.xcarchive"
''')
    script(self.root / ".mise/tools/adhoc/export.sh", '''
test -n "$MUAPPS_ASC_PRIVATE_KEY" && test -d "$1"
scheme="$(basename "$1" .xcarchive)"
echo "export $scheme" >> "$CALLS"
test "$scheme" != "${FAIL_EXPORT:-}"
echo signed > "$2"
''')
    script(self.root / ".mise/tasks/deploy", '''
test "$2" = "--yes" && test -n "$MUAPPS_ASC_PRIVATE_KEY"
echo "asc $1" >> "$CALLS"
test "$1" != "${FAIL_ASC:-}"
''')
    self.commit()
    self.schemes = list(json.loads((self.root / ".mise/tools/adhoc/schemes.json").read_text()))
    self.apps = [app["name"] for app in json.loads((self.root / ".mise/appstore-apps.json").read_text())["apps"]]

  def publish(self, *args, **env):
    result = subprocess.run(["bash", ".mise/tasks/publish", *args], cwd=self.root,
      stdin=subprocess.DEVNULL, env={**self.env, **env}, capture_output=True, text=True)
    self.assertNotIn(CREDENTIALS["MUAPPS_ASC_PRIVATE_KEY"], result.stdout + result.stderr)
    return result

  def test_single_app_by_scheme_or_catalog_name(self):
    for args, expected in [
      (("Farg", "--only", "tuist"), ["archive Farg", "export Farg", "share Farg"]),
      (("--only", "asc", "Farg"), ["asc Färg"]),
      (("Färg",), ["archive Farg", "export Farg", "share Farg", "asc Färg"]),
      (("Journal", "--only", "tuist"), ["archive Tinycurve", "export Tinycurve", "share Tinycurve"]),
      (("Tinycurve", "--only", "asc"), ["asc Journal"]),
      (("VoiceRecorder",), ["archive VoiceRecorder", "export VoiceRecorder", "share VoiceRecorder"]),
    ]:
      with self.subTest(args=args):
        self.log.write_text("")
        result = self.publish(*args, "--yes")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.log.read_text().splitlines(), expected)

  def test_only_supported_xcode_versions_publish(self):
    for version, is_supported in [("27.2", True), ("27.3", True), ("27.1", False), ("27.2.1", False), ("27.4", False)]:
      with self.subTest(version=version):
        self.log.write_text("")
        result = self.publish("Farg", "--only", "tuist", "--yes", XCODE=version)
        self.assertEqual(result.returncode == 0, is_supported, result.stderr)
        self.assertEqual(bool(self.log.read_text()), is_supported)

  def test_single_app_plan_and_invalid_targets_never_upload(self):
    result = self.publish("Farg", "--only", "tuist", "--dry-run", MUAPPS_ASC_PRIVATE_KEY="")
    self.assertEqual(result.stdout, "Tuist (adhoc):\nFarg\n")
    for args in [("Unknown",), ("",), ("Farg", "Verse"), ("VoiceRecorder", "--only", "asc")]:
      self.assertNotEqual(self.publish(*args, "--yes").returncode, 0)
    self.assertFalse(self.log.exists())

  def test_actions_build_number_oidc_and_install_link(self):
    summary = self.log.parent / "summary"
    result = self.publish("Farg", "--only", "tuist", "--yes", GITHUB_ACTIONS="true",
      MUAPPS_ADHOC_BUILD="395.1.2", RUNNER_TEMP=str(self.log.parent), GITHUB_STEP_SUMMARY=str(summary))
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(self.log.read_text().splitlines(), ["archive Farg", "export Farg", "share Farg"])
    self.assertEqual(summary.read_text().strip(), "[Install Farg](https://tuist.dev/preview)")

  def test_complete_run_uses_catalog_order_with_all_exports_before_first_upload(self):
    result = self.publish("--yes")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(self.log.read_text().splitlines(),
      [f"{op} {scheme}" for scheme in self.schemes for op in ("archive", "export")]
      + [f"share {scheme}" for scheme in self.schemes] + [f"asc {app}" for app in self.apps])

  def test_last_export_failure_blocks_every_upload(self):
    self.assertNotEqual(self.publish("--yes", FAIL_EXPORT=self.schemes[-1]).returncode, 0)
    self.assertFalse(any(line.startswith(("asc ", "share ")) for line in self.log.read_text().splitlines()))

  def test_failed_upload_does_not_hide_later_independent_results(self):
    result = self.publish("--yes", FAIL_SHARE="Verse", FAIL_ASC="Journal")
    self.assertNotEqual(result.returncode, 0)
    self.assertIn("Failed to share Verse", result.stderr)
    self.assertIn("upload failed: Journal", result.stderr)
    self.assertEqual(self.log.read_text().splitlines()[-1], f"asc {self.apps[-1]}")

  def test_only_asc_does_not_require_tuist_preview_login(self):
    result = self.publish("--only", "asc", "--yes", FAIL_AUTH="1")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(self.log.read_text().splitlines(), [f"asc {app}" for app in self.apps])

  def test_only_tuist_does_not_deploy_to_apple(self):
    result = self.publish("--only", "tuist", "--yes")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertFalse(any(line.startswith("asc ") for line in self.log.read_text().splitlines()))

  def test_offline_plan_and_preflight_failures_do_not_build(self):
    self.assertEqual(self.publish("--dry-run", MUAPPS_ASC_PRIVATE_KEY="").returncode, 0)
    for args, env in [(("--only", "unknown"), {}), ((), {}), (("--yes",), {"FAIL_AUTH": "1"}),
                      (("--yes",), {"MUAPPS_ASC_PRIVATE_KEY": ""})]:
      self.assertNotEqual(self.publish(*args, **env).returncode, 0)
    (self.root / "untracked").touch()
    self.git("config", "status.showUntrackedFiles", "no")
    self.assertNotEqual(self.publish("--yes").returncode, 0)
    self.assertFalse(self.log.exists())

  def test_only_untracked_generated_brightroom_outputs_are_ignored(self):
    sub = "submodules/Brightroom"
    path = self.root / sub
    path.mkdir(parents=True)
    self.git("-C", sub, "init", "-q")
    (path / "source").touch()
    self.git("-C", sub, "add", "source")
    self.git("-C", sub, "commit", "-qm", "fixture")
    self.git("config", "diff.ignoreSubmodules", "all")
    self.git("-C", sub, "config", "status.showUntrackedFiles", "no")
    self.commit()

    def status():
      return subprocess.check_output(["bash", ".mise/tools/deploy/worktree-status.sh"],
        cwd=self.root, env=self.env, text=True).strip()

    (path / "Derived").mkdir()
    (path / "Derived/generated").touch()
    self.assertFalse(status())
    extra = path / "new-source"
    extra.touch()
    self.assertTrue(status())
    extra.unlink()
    (path / "source").write_text("tracked edit")
    self.assertTrue(status())
    self.git("-C", sub, "commit", "-qam", "new revision")
    self.assertTrue(status())
