"""Exercise deployment selection and workflow shell steps without Apple access."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from unittest.mock import patch

import changed_apps


ROOT = Path(__file__).resolve().parents[3]
CATALOG = json.loads((ROOT / ".mise/appstore-apps.json").read_text())
APP_NAMES = [app["name"] for app in CATALOG["apps"]]
ADHOC_SCHEMES = list(json.loads((ROOT / ".mise/tools/adhoc/schemes.json").read_text()))


class ChangedAppSelectionTests(unittest.TestCase):
  def test_each_apps_sources_resources_and_configuration_select_only_that_app(self):
    for app in CATALOG["apps"]:
      directory = str(Path(app["project_path"]).parent)
      for path in ("Sources/App.swift", "Resources/help.md", "Icon.icon/icon.json",
                   "Info.plist", "Project.swift", "xcconfig/Version.xcconfig"):
        with self.subTest(app=app["name"], path=path):
          self.assertEqual(changed_apps.select_apps(CATALOG, [f"{directory}/{path}"]), [app["name"]])

  def test_multiple_apps_are_deduplicated_in_catalog_order(self):
    paths = [app["project_path"] for app in reversed(CATALOG["apps"])] * 2
    self.assertEqual(changed_apps.select_apps(CATALOG, paths), APP_NAMES)

  def test_shared_modules_select_their_consumers(self):
    for path, expected in (
      ("Shared/MuComponents/Control.swift", ["Verse", "Färg"]),
      ("Shared/MuDesignSystem/Colors.swift", ["Färg"]),
      ("Shared/Project.swift", ["Verse", "Färg"]),
    ):
      with self.subTest(path=path):
        self.assertEqual(changed_apps.select_apps(CATALOG, [path]), expected)

  def test_local_package_files_and_submodule_pointers_select_their_consumers(self):
    for directory, expected in (
      ("submodules/Brightroom", ["Journal", "Färg"]),
      ("submodules/swiftui-snap-dragging-modifier", ["Journal"]),
      ("submodules/swift-state-graph", ["Verse", "Färg"]),
    ):
      for path in (directory, f"{directory}/Package.swift", f"{directory}/Sources/Code.swift"):
        with self.subTest(path=path):
          self.assertEqual(changed_apps.select_apps(CATALOG, [path]), expected)

  def test_shared_manifest_and_toolchain_changes_select_all_catalog_apps(self):
    for path in ("Tuist.swift", "Workspace.swift", "mise.toml", "Tuist/Package.swift",
                 "Tuist/Package.resolved", "Tuist/ProjectDescriptionHelpers/Settings.swift"):
      with self.subTest(path=path):
        self.assertEqual(changed_apps.select_apps(CATALOG, [path]), APP_NAMES)

  def test_app_tests_and_documentation_do_not_select_apps(self):
    for app in CATALOG["apps"]:
      directory = str(Path(app["project_path"]).parent)
      for path in ("Tests/UnitTests.swift", "UITests/Flow.swift", "docs/SPECIFICATION.md",
                   "docs/example.png", "README.md", "AGENTS.md", "AGENT.md", "CLAUDE.md"):
        with self.subTest(app=app["name"], path=path):
          self.assertEqual(changed_apps.select_apps(CATALOG, [f"{directory}/{path}"]), [])

  def test_experiments_non_catalog_apps_and_deployment_only_changes_do_not_upload(self):
    paths = [
      "Experiments/HelloWorld/Sources/App.swift", "Apps/Fil/Project.swift",
      "Apps/VoiceRecorder/Sources/App.swift", "docs/SPECIFICATION.md", "README.md",
      ".github/workflows/deploy-changed-apps.yml", ".mise/tasks/deploy",
      ".mise/tools/deploy/changed_apps.py", ".mise/appstore-apps.json",
      "Shared/MuComponents/README.md", "Tuist/README.md",
    ]
    self.assertEqual(changed_apps.select_apps(CATALOG, paths), [])

  def test_directory_prefixes_do_not_match_siblings(self):
    paths = ["Apps/VerseCopy/Project.swift", "Shared/MuComponentsOther/View.swift",
             "submodules/Brightroom-old", "TuistOther/Package.swift"]
    self.assertEqual(changed_apps.select_apps(CATALOG, paths), [])

  def test_new_catalog_app_needs_no_selector_code_change(self):
    catalog = {"apps": [{"name": "New App", "project_path": "Apps/New/Project.swift"}]}
    self.assertEqual(changed_apps.select_apps(catalog, ["Apps/New/Sources/App.swift"]), ["New App"])

  def test_empty_changes_select_nothing(self):
    self.assertEqual(changed_apps.select_apps(CATALOG, []), [])

  def test_adhoc_selection_uses_scheme_names_and_includes_ota_only_dependencies(self):
    for path, expected in (
      ("Apps/VoiceRecorder/Sources/Recorder.swift", ["VoiceRecorder"]),
      ("Apps/Journal/Project.swift", ["Tinycurve"]),
      ("Shared/MuDesignSystem/Colors.swift", ["Farg", "VoiceRecorder"]),
      ("submodules/Brightroom", ["Tinycurve", "Farg"]),
      ("Tuist/Package.resolved", ADHOC_SCHEMES),
      (".mise/tools/adhoc/install.html", ADHOC_SCHEMES),
      (".github/workflows/deploy-adhoc-ota.yml", ADHOC_SCHEMES),
      (".mise/tools/deploy/archive.sh", ADHOC_SCHEMES),
      (".mise/tools/adhoc/test_export.py", []),
      (".mise/tasks/deploy", []),
      ("Experiments/HelloWorld/Project.swift", []),
      ("Apps/VoiceRecorder/Tests/RecorderTests.swift", []),
      ("Apps/Journal/docs/SPECIFICATION.md", []),
    ):
      with self.subTest(path=path):
        self.assertEqual(changed_apps.select_adhoc_schemes(CATALOG, [path]), expected)


class PushDiffTests(unittest.TestCase):
  def setUp(self):
    directory = tempfile.TemporaryDirectory(prefix="MuApps-changed-apps-test-")
    self.addCleanup(directory.cleanup)
    self.root = Path(directory.name)
    self.env = {
      **os.environ,
      "GIT_AUTHOR_NAME": "Deployment fixture", "GIT_AUTHOR_EMAIL": "fixture@example.invalid",
      "GIT_COMMITTER_NAME": "Deployment fixture", "GIT_COMMITTER_EMAIL": "fixture@example.invalid",
    }
    self.git("init", "-q")
    helper = self.root / ".mise/tools/deploy/changed_apps.py"
    helper.parent.mkdir(parents=True)
    shutil.copy(ROOT / ".mise/tools/deploy/changed_apps.py", helper)
    schemes = self.root / ".mise/tools/adhoc/schemes.json"
    schemes.parent.mkdir()
    shutil.copy(ROOT / ".mise/tools/adhoc/schemes.json", schemes)
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps(CATALOG))
    for app in CATALOG["apps"]:
      project = self.root / app["project_path"]
      project.parent.mkdir(parents=True)
      project.write_text("fixture project\n")
      source = project.parent / "Sources/App.swift"
      source.parent.mkdir()
      source.write_text("fixture source\n")
    self.before = self.commit()

  def git(self, *args):
    return subprocess.check_output(["git", *args], cwd=self.root, env=self.env, stderr=subprocess.PIPE).decode().strip()

  def commit(self):
    self.git("add", "-A")
    self.git("commit", "-qm", "fixture")
    return self.git("rev-parse", "HEAD")

  def paths(self, before, after):
    with patch.object(changed_apps, "ROOT", self.root):
      return changed_apps.changed_paths(before, after)

  def cli(self, before, after, *args):
    return subprocess.run(
      [sys.executable, ".mise/tools/deploy/changed_apps.py", before, after, *args],
      cwd=self.root, env=self.env, capture_output=True, text=True,
    )

  def run_workflow_step(self, workflow, step, **variables):
    source = (ROOT / ".github/workflows" / workflow).read_text()
    body = source.split(f"      - name: {step}\n", 1)[1]
    lines = []
    for line in body.split("        run: |\n", 1)[1].splitlines():
      if line and not line.startswith("          "):
        break
      lines.append(line)
    script = textwrap.dedent("\n".join(lines))
    output = self.root / "github-output"
    output.write_text("")
    result = subprocess.run(
      ["bash", "-c", script], cwd=self.root,
      env={**self.env, **variables, "GITHUB_OUTPUT": str(output)}, capture_output=True, text=True,
    )
    return result, output.read_text()

  def test_complete_push_range_includes_every_commit(self):
    (self.root / "Apps/Verse/Sources/App.swift").write_text("verse changed\n")
    self.commit()
    (self.root / "Apps/Farg/Sources/App.swift").write_text("farg changed\n")
    after = self.commit()
    self.assertEqual(changed_apps.select_apps(CATALOG, self.paths(self.before, after)), ["Verse", "Färg"])

  def test_deleted_source_still_selects_its_app(self):
    (self.root / "Apps/Verse/Sources/App.swift").unlink()
    after = self.commit()
    self.assertEqual(changed_apps.select_apps(CATALOG, self.paths(self.before, after)), ["Verse"])

  def test_cross_app_rename_selects_both_apps(self):
    (self.root / "Apps/Verse/Sources/App.swift").rename(self.root / "Apps/Farg/Sources/Moved.swift")
    after = self.commit()
    self.assertEqual(changed_apps.select_apps(CATALOG, self.paths(self.before, after)), ["Verse", "Färg"])

  def test_null_delimited_paths_preserve_spaces_unicode_and_newlines(self):
    name = "Apps/Verse/Sources/long name\n🦊.swift"
    (self.root / name).write_text("fixture\n")
    after = self.commit()
    self.assertEqual(self.paths(self.before, after), [name])

  def test_more_than_github_path_filter_limit_is_not_truncated(self):
    docs = self.root / "docs"
    docs.mkdir()
    for index in range(400):
      (docs / f"{index}.md").touch()
    (self.root / "Apps/Verse/Sources/App.swift").write_text("changed\n")
    after = self.commit()
    paths = self.paths(self.before, after)
    self.assertEqual(len(paths), 401)
    self.assertEqual(changed_apps.select_apps(CATALOG, paths), ["Verse"])

  def test_initial_push_compares_against_the_empty_tree(self):
    self.assertEqual(changed_apps.select_apps(CATALOG, self.paths("0" * 40, self.before)), APP_NAMES)

  def test_identical_revisions_produce_empty_json_array(self):
    result = self.cli(self.before, self.before)
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(result.stdout, "[]\n")

  def test_missing_revision_fails_without_emitting_a_selection(self):
    result = self.cli("f" * 40, self.before)
    self.assertNotEqual(result.returncode, 0)
    self.assertEqual(result.stdout, "")

  def test_cli_outputs_unicode_app_name_as_json(self):
    (self.root / "Apps/Farg/Sources/App.swift").write_text("changed\n")
    result = self.cli(self.before, self.commit())
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(json.loads(result.stdout), ["Färg"])

  def test_supersession_checks_the_app_not_just_the_main_sha(self):
    (self.root / "Apps/Verse/Sources/App.swift").write_text("changed\n")
    after = self.commit()
    for app, expected in (("Verse", True), ("Journal", False), ("Removed App", True)):
      with self.subTest(app=app):
        result = self.cli(self.before, after, "--is-superseded", app)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), expected)

  def test_unchanged_latest_revision_is_not_superseded(self):
    result = self.cli(self.before, "HEAD", "--is-superseded", "Verse")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertFalse(json.loads(result.stdout))

  def test_removing_an_app_from_the_latest_catalog_skips_its_queued_build(self):
    catalog = {**CATALOG, "apps": [app for app in CATALOG["apps"] if app["name"] != "Verse"]}
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps(catalog))
    result = self.cli(self.before, self.commit(), "--is-superseded", "Verse")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertTrue(json.loads(result.stdout))

  def test_reverting_an_app_change_supersedes_the_older_build(self):
    source = self.root / "Apps/Verse/Sources/App.swift"
    source.write_text("changed\n")
    older = self.commit()
    source.write_text("fixture source\n")
    result = self.cli(older, self.commit(), "--is-superseded", "Verse")
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertTrue(json.loads(result.stdout))

  def test_missing_catalog_fails_closed(self):
    (self.root / ".mise/appstore-apps.json").unlink()
    result = self.cli(self.before, self.before)
    self.assertNotEqual(result.returncode, 0)
    self.assertEqual(result.stdout, "")

  def test_workflow_writes_empty_selection_for_documentation_only(self):
    (self.root / "README.md").write_text("documentation\n")
    result, output = self.run_workflow_step(
      "deploy-changed-apps.yml", "Select affected release apps",
      BEFORE_SHA=self.before, AFTER_SHA=self.commit(),
    )
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(output, "apps=[]\n")

  def test_workflow_does_not_hide_selection_failures(self):
    result, output = self.run_workflow_step(
      "deploy-changed-apps.yml", "Select affected release apps",
      BEFORE_SHA="f" * 40, AFTER_SHA=self.before,
    )
    self.assertNotEqual(result.returncode, 0)
    self.assertEqual(output, "")

  def test_adhoc_workflow_selects_complete_push_without_adding_voice_recorder_to_asc(self):
    source = self.root / "Apps/VoiceRecorder/Sources/Recorder.swift"
    source.parent.mkdir(parents=True)
    source.touch()
    self.commit()
    (self.root / "README.md").touch()
    after = self.commit()
    for step, expected in (
      ("Select affected Ad Hoc schemes", 'schemes=["VoiceRecorder"]'),
      ("Select affected release apps", "apps=[]"),
    ):
      result, output = self.run_workflow_step("deploy-changed-apps.yml", step,
                                               BEFORE_SHA=self.before, AFTER_SHA=after)
      self.assertEqual(result.returncode, 0, result.stderr)
      self.assertEqual(output.strip(), expected)

  def test_adhoc_documentation_only_push_skips_but_dispatch_can_build_the_complete_site(self):
    (self.root / "README.md").touch()
    after = self.commit()
    result, output = self.run_workflow_step(
      "deploy-changed-apps.yml", "Select affected Ad Hoc schemes", BEFORE_SHA=self.before, AFTER_SHA=after,
    )
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(output, "schemes=[]\n")
    result, output = self.run_workflow_step(
      "deploy-adhoc-ota.yml", "Select complete site unless a newer main revision affects it",
      GITHUB_SHA=self.before,
    )
    self.assertEqual(result.returncode, 0, result.stderr)
    outputs = dict(line.split("=", 1) for line in output.splitlines())
    self.assertEqual(json.loads(outputs["schemes"]), ADHOC_SCHEMES)
    self.assertEqual(outputs["build"], "1")

  def test_queued_site_skips_newer_qualifying_changes_but_fails_on_unknown_revision(self):
    (self.root / "Apps/Farg/Sources/App.swift").unlink()
    self.commit()
    for revision, success, expected in ((self.before, True, "schemes=[]\n"), ("f" * 40, False, "")):
      result, output = self.run_workflow_step(
        "deploy-adhoc-ota.yml", "Select complete site unless a newer main revision affects it",
        GITHUB_SHA=revision,
      )
      self.assertEqual(result.returncode == 0, success, result.stderr)
      self.assertEqual(output, expected)

  def test_publish_job_rechecks_freshness_even_when_retried_without_preparation(self):
    (self.root / "README.md").touch()
    self.commit()
    for newer in (False, True):
      if newer:
        (self.root / "Apps/Farg/Sources/App.swift").unlink()
        self.commit()
      result, output = self.run_workflow_step(
        "deploy-adhoc-ota.yml", "Check revision immediately before deploying", GITHUB_SHA=self.before,
      )
      self.assertEqual(result.returncode, 0, result.stderr)
      self.assertEqual(output.strip(), 'newer=["Farg"]' if newer else "newer=[]")

  def test_queued_revision_is_skipped_only_when_that_app_changed(self):
    (self.root / "Apps/Journal/Sources/App.swift").write_text("newer journal\n")
    self.commit()
    for app, skip in (("Verse", "false"), ("Journal", "true")):
      with self.subTest(app=app):
        result, output = self.run_workflow_step(
          "deploy-appstoreconnect.yml", "Skip superseded automatic deployments",
          PUSH_SHA=self.before, DEPLOY_APP=app,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output, f"skip={skip}\n")

  def test_supersession_failure_does_not_permit_deployment(self):
    result, output = self.run_workflow_step(
      "deploy-appstoreconnect.yml", "Skip superseded automatic deployments",
      PUSH_SHA="f" * 40, DEPLOY_APP="Verse",
    )
    self.assertNotEqual(result.returncode, 0)
    self.assertEqual(output, "")


if __name__ == "__main__":
  unittest.main()
