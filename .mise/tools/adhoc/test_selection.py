import json
from pathlib import Path
import shutil
import subprocess
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "deploy"))
import changed_apps
from test_changed_apps import CATALOG, ROOT, PushDiffFixture


SCHEMES_PATH = ".mise/tools/adhoc/schemes.json"
ADHOC_SCHEMES = list(json.loads((ROOT / SCHEMES_PATH).read_text()))


class SelectionTests(unittest.TestCase):
  def test_adhoc_selection_uses_scheme_names_and_includes_ota_only_dependencies(self):
    for path, expected in (
      ("Apps/VoiceRecorder/Sources/Recorder.swift", ["VoiceRecorder"]),
      ("Apps/Journal/Project.swift", ["Tinycurve"]),
      ("Shared/MuDesignSystem/Colors.swift", ["Farg", "VoiceRecorder"]),
      ("submodules/Brightroom", ["Tinycurve", "Farg"]),
      ("Tuist/Package.resolved", ADHOC_SCHEMES),
      (".mise/tools/adhoc/share.sh", ADHOC_SCHEMES),
      ("Tuist.swift", ADHOC_SCHEMES),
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


class WorkflowTests(PushDiffFixture):
  extra_files = (SCHEMES_PATH,)

  def test_generate_workspace_without_package_credentials(self):
    tuist = self.root / "tuist"
    tuist.write_text('#!/bin/sh\necho "$@"\n')
    tuist.chmod(0o755)
    result, _ = self.run_workflow_step(
      "deploy-adhoc-ota.yml", "Generate workspace", PATH=f"{self.root}:/usr/bin:/bin",
    )
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(result.stdout.splitlines(), ["install", "generate --no-open"])

  @unittest.skipUnless(shutil.which("ruby"), "Workflow structure check uses Ruby's YAML parser")
  def test_every_export_must_succeed_before_any_preview_can_publish(self):
    workflow = ROOT / ".github/workflows/deploy-adhoc-ota.yml"
    jobs = json.loads(subprocess.check_output([
      "ruby", "-ryaml", "-rjson", "-e", 'puts YAML.load_file(ARGV[0])["jobs"].to_json', str(workflow),
    ]))
    self.assertEqual(ADHOC_SCHEMES, ["Verse", "Tinycurve", "AmbientLight", "Farg", "VoiceRecorder"])
    self.assertEqual(jobs["archive"]["strategy"]["matrix"], jobs["publish"]["strategy"]["matrix"])
    self.assertEqual(jobs["archive"]["strategy"]["matrix"]["scheme"], "${{ fromJSON(needs.prepare.outputs.schemes) }}")
    self.assertIn("archive", jobs["publish"]["needs"])
    self.assertNotIn("if", jobs["publish"])  # Default success() gate includes the entire archive matrix.
    self.assertNotIn("continue-on-error", jobs["archive"])

  def test_team_catalog_change_refreshes_all_ota_builds_without_asc_upload(self):
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps({**CATALOG, "team_id": "NEWTEAM"}))
    after = self.commit()
    for flags, expected in [(("--adhoc",), ADHOC_SCHEMES), ((), [])]:
      result = self.cli(self.before, after, *flags)
      self.assertEqual(result.returncode, 0, result.stderr)
      self.assertEqual(json.loads(result.stdout), expected)

  def test_missing_shared_scheme_fails_only_the_ota_selector(self):
    catalog = {**CATALOG, "apps": [app for app in CATALOG["apps"] if app["scheme"] != "Farg"]}
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps(catalog))
    (self.root / "Apps/Verse/Sources/App.swift").unlink()
    after = self.commit()
    ota = self.cli(self.before, after, "--adhoc")
    self.assertNotEqual(ota.returncode, 0)
    self.assertEqual(ota.stdout, "")
    asc = self.cli(self.before, after)
    self.assertEqual(asc.returncode, 0, asc.stderr)
    self.assertEqual(json.loads(asc.stdout), ["Verse"])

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

  def test_docs_only_push_skips_but_new_dispatch_builds_have_unique_versions(self):
    (self.root / "README.md").touch()
    after = self.commit()
    result, output = self.run_workflow_step(
      "deploy-changed-apps.yml", "Select affected Ad Hoc schemes", BEFORE_SHA=self.before, AFTER_SHA=after,
    )
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(output, "schemes=[]\n")
    for event, run, build in (("push", "90", "1"), ("workflow_dispatch", "99", "1.0.99"),
                              ("workflow_dispatch", "100", "1.1.0")):
      result, output = self.run_workflow_step(
        "deploy-adhoc-ota.yml", "Select preview builds unless a newer main revision affects them",
        GITHUB_SHA=self.before, PRIVATE_REPOSITORY="true",
        GITHUB_EVENT_NAME=event, GITHUB_RUN_NUMBER=run,
      )
      self.assertEqual(result.returncode, 0, result.stderr)
      outputs = dict(line.split("=", 1) for line in output.splitlines())
      self.assertEqual(json.loads(outputs["schemes"]), ADHOC_SCHEMES)
      self.assertEqual(outputs["build"], build)

  def test_public_artifact_staging_fails_before_archive(self):
    result, output = self.run_workflow_step(
      "deploy-adhoc-ota.yml", "Select preview builds unless a newer main revision affects them",
      GITHUB_SHA=self.before, PRIVATE_REPOSITORY="false",
    )
    self.assertNotEqual(result.returncode, 0)
    self.assertEqual(output, "")

  def test_queued_previews_skip_newer_qualifying_changes_but_fail_on_unknown_revision(self):
    (self.root / "Apps/Farg/Sources/App.swift").unlink()
    self.commit()
    for revision, success, expected in ((self.before, True, "schemes=[]\n"), ("f" * 40, False, "")):
      result, output = self.run_workflow_step(
        "deploy-adhoc-ota.yml", "Select preview builds unless a newer main revision affects them",
        GITHUB_SHA=revision,
      )
      self.assertEqual(result.returncode == 0, success, result.stderr)
      self.assertEqual(output, expected)

  def test_publish_job_rechecks_freshness_even_when_retried_without_preparation(self):
    (self.root / "README.md").touch()
    self.commit()
    for newer in (False, True):
      if newer:
        (self.root / "github-output").unlink()
        (self.root / "Apps/Farg/Sources/App.swift").unlink()
        self.commit()
      latest = self.git("rev-parse", "HEAD")
      for attempt in ("1", "2"):
        with self.subTest(newer=newer, attempt=attempt):
          self.git("checkout", "--detach", latest)
          result, output = self.run_workflow_step(
            "deploy-adhoc-ota.yml", "Check revision immediately before deploying",
            GITHUB_SHA=self.before, GITHUB_RUN_ATTEMPT=attempt,
          )
          self.assertEqual(result.returncode, 0, result.stderr)
          self.assertEqual(output.strip(), "publish=false" if newer and attempt == "2" else "publish=true")
          self.assertEqual(self.git("rev-parse", "HEAD"), latest if newer and attempt == "2" else self.before)
