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


def workflow_jobs(name):
  path = ROOT / ".github/workflows" / name
  return json.loads(subprocess.check_output([
    "ruby", "-ryaml", "-rjson", "-e", 'puts YAML.load_file(ARGV[0])["jobs"].to_json', str(path),
  ]))


class SelectionTests(unittest.TestCase):
  def test_adhoc_selection_uses_scheme_names_and_includes_ota_only_dependencies(self):
    for path, expected in (
      ("Apps/VoiceRecorder/ios/Sources/Recorder.swift", ["VoiceRecorder"]),
      ("Apps/Journal/ios/Project.swift", ["Tinycurve"]),
      ("Shared/ChatGPTPlan/Model.swift", ["Verse"]),
      ("Shared/ChatGPTPlanUI/ChatGPTRequestSheet.swift", ["Verse"]),
      ("Experiments/ChatGPTPlanDemo/Sources/ContentView.swift", []),
      ("Shared/MuAppRuntime/AppRuntime.swift", ADHOC_SCHEMES),
      ("Shared/MuDesignSystem/Colors.swift", ["Farg", "VoiceRecorder"]),
      ("submodules/Brightroom", ["Tinycurve", "Farg"]),
      ("Tuist/Package.resolved", ADHOC_SCHEMES),
      (".mise/tools/adhoc/share.sh", []),
      ("Tuist.swift", ADHOC_SCHEMES),
      (".github/workflows/deploy-adhoc-ota.yml", []),
      (".mise/tools/deploy/archive.sh", []),
      (SCHEMES_PATH, []),
      (".mise/tools/adhoc/test_export.py", []),
      (".mise/tasks/deploy", []),
      ("Experiments/HelloWorld/Project.swift", []),
      ("Apps/VoiceRecorder/ios/Tests/RecorderTests.swift", []),
      ("Apps/Journal/ios/docs/SPECIFICATION.md", []),
    ):
      with self.subTest(path=path):
        self.assertEqual(changed_apps.select_apps(changed_apps.adhoc_catalog(CATALOG), [path]), expected)


class WorkflowTests(PushDiffFixture):
  extra_files = (SCHEMES_PATH, ".mise/tools/deploy/publish-plan.jq")

  def test_manual_preview_selection(self):
    for app, scheme in [("Farg", "Farg"), ("Journal", "Tinycurve"), ("unknown", None)]:
      result, output = self.run_workflow_step(
        "deploy-adhoc-ota.yml", "Prepare preview matrix and build number",
        APP=app, GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_RUN_NUMBER="101",
      )
      self.assertEqual(result.returncode == 0, scheme is not None, result.stderr)
      self.assertEqual(output, f'schemes=["{scheme}"]\nbuild=1.1.1\n' if scheme else "")

  @unittest.skipUnless(shutil.which("ruby"), "Workflow structure check uses Ruby's YAML parser")
  def test_one_reusable_workflow_entry_per_catalog_scheme(self):
    catalog = json.loads((ROOT / ".mise/appstore-apps.json").read_text())
    expected = {scheme: None for scheme in ADHOC_SCHEMES}
    expected.update({app["scheme"]: app["name"] for app in catalog["apps"]})
    entries = []
    for workflow in (ROOT / ".github/workflows").glob("deploy-*.yml"):
      job = workflow_jobs(workflow.name).get("deploy", {})
      if job.get("uses") == "./.github/workflows/deploy-app.yml":
        entries.append((job["with"]["scheme"], job["with"].get("app")))
    self.assertCountEqual(entries, expected.items())

    caller = workflow_jobs("deploy-app.yml")
    self.assertEqual(set(caller), {"select", "deploy", "adhoc"})
    for channel in ("deploy", "adhoc"):
      self.assertEqual(caller[channel]["needs"], "select")
    self.assertIn("inputs.scheme", caller["adhoc"]["with"]["schemes"])
    self.assertIn("inputs.scheme", caller["adhoc"]["if"])
    self.assertIn("inputs.app", caller["deploy"]["if"])

  def test_selected_schemes_export_and_share_on_the_same_runner_without_public_artifacts(self):
    preview = workflow_jobs("deploy-adhoc-ota.yml")
    self.assertNotIn("-artifact@", json.dumps(preview))
    publish = preview["publish"]
    self.assertEqual(publish["strategy"]["matrix"]["scheme"], "${{ fromJSON(needs.prepare.outputs.schemes) }}")
    self.assertFalse(publish["strategy"]["fail-fast"])
    self.assertIn("matrix.scheme", publish["concurrency"]["group"])
    self.assertFalse(publish["concurrency"]["cancel-in-progress"])
    steps = publish["steps"]
    names = [step.get("name") for step in steps]
    task = steps[names.index("Publish preview to Tuist")]
    self.assertEqual(task["run"], 'mise publish "$SCHEME" --only tuist --yes')
    self.assertEqual(task["env"]["MUAPPS_ADHOC_BUILD"], "${{ needs.prepare.outputs.build }}")
    self.assertEqual(names[-1], "Report superseded revision")
    self.assertEqual(steps[-1]["if"], "steps.latest.outputs.skip == 'true'")
    for step in steps[names.index("Skip superseded previews") + 1:-1]:
      self.assertEqual(step["if"], "steps.latest.outputs.skip == 'false'")
      self.assertNotIn("continue-on-error", step)

  def test_catalog_only_change_does_not_trigger_distribution(self):
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps({**CATALOG, "team_id": "NEWTEAM"}))
    after = self.commit()
    for flags in [("--adhoc",), ()]:
      result = self.cli(self.before, after, *flags)
      self.assertEqual(result.returncode, 0, result.stderr)
      self.assertEqual(json.loads(result.stdout), [])

  def test_missing_shared_scheme_fails_only_the_ota_selector(self):
    catalog = {**CATALOG, "apps": [app for app in CATALOG["apps"] if app["scheme"] != "Farg"]}
    (self.root / ".mise/appstore-apps.json").write_text(json.dumps(catalog))
    (self.root / "Apps/Verse/ios/Sources/App.swift").unlink()
    after = self.commit()
    ota = self.cli(self.before, after, "--adhoc")
    self.assertNotEqual(ota.returncode, 0)
    self.assertEqual(ota.stdout, "")
    asc = self.cli(self.before, after)
    self.assertEqual(asc.returncode, 0, asc.stderr)
    self.assertEqual(json.loads(asc.stdout), ["Verse"])

  def test_adhoc_workflow_selects_complete_push_without_adding_voice_recorder_to_asc(self):
    source = self.root / "Apps/VoiceRecorder/ios/Sources/Recorder.swift"
    source.parent.mkdir(parents=True)
    source.touch()
    self.commit()
    (self.root / "README.md").touch()
    after = self.commit()
    for step, expected in (
      ("Select affected Ad Hoc schemes", 'schemes=["VoiceRecorder"]'),
      ("Select affected release apps", "apps=[]"),
    ):
      result, output = self.run_workflow_step("deploy-app.yml", step,
                                               BEFORE_SHA=self.before, AFTER_SHA=after)
      self.assertEqual(result.returncode, 0, result.stderr)
      self.assertEqual(output.strip(), expected)

  def test_docs_only_push_skips_previews(self):
    (self.root / "README.md").touch()
    after = self.commit()
    result, output = self.run_workflow_step(
      "deploy-app.yml", "Select affected Ad Hoc schemes", BEFORE_SHA=self.before, AFTER_SHA=after,
    )
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual(output, "schemes=[]\n")

  def test_push_builds_only_selected_schemes_and_dispatch_refreshes_all_with_a_unique_version(self):
    for event, run, schemes, build in (
      ("push", "90", ["Tinycurve", "Farg"], "1"),
      ("workflow_dispatch", "99", ADHOC_SCHEMES, "1.0.99"),
      ("workflow_dispatch", "100", ADHOC_SCHEMES, "1.1.0"),
    ):
      result, output = self.run_workflow_step(
        "deploy-adhoc-ota.yml", "Prepare preview matrix and build number",
        SCHEMES='["Tinycurve","Farg"]' if event == "push" else "",
        GITHUB_EVENT_NAME=event, GITHUB_RUN_NUMBER=run,
      )
      self.assertEqual(result.returncode, 0, result.stderr)
      outputs = dict(line.split("=", 1) for line in output.splitlines())
      self.assertEqual(json.loads(outputs["schemes"]), schemes)
      self.assertEqual(outputs["build"], build)

  def test_unknown_revision_fails_before_archive(self):
    result, output = self.run_workflow_step(
      "deploy-adhoc-ota.yml", "Skip superseded previews", GITHUB_SHA="f" * 40, SCHEME="Farg",
    )
    self.assertNotEqual(result.returncode, 0)
    self.assertEqual(output, "")

  def test_queued_previews_and_retries_skip_only_superseded_or_removed_schemes(self):
    (self.root / "Apps/Farg/ios/Sources/App.swift").unlink()
    schemes = json.loads((self.root / SCHEMES_PATH).read_text())
    del schemes["VoiceRecorder"]
    (self.root / SCHEMES_PATH).write_text(json.dumps(schemes))
    latest = self.commit()
    for scheme, skip in (("Farg", True), ("VoiceRecorder", True), ("Tinycurve", False)):
      for attempt in ("1", "2"):
        with self.subTest(scheme=scheme, attempt=attempt):
          self.git("checkout", "--detach", latest)
          result, output = self.run_workflow_step(
            "deploy-adhoc-ota.yml", "Skip superseded previews",
            GITHUB_SHA=self.before, GITHUB_RUN_ATTEMPT=attempt, SCHEME=scheme,
          )
          self.assertEqual(result.returncode, 0, result.stderr)
          self.assertEqual(output.strip(), "skip=true" if skip else "skip=false")
          self.assertEqual(self.git("rev-parse", "HEAD"), latest if skip else self.before)
