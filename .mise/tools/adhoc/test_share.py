import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest


ROOT = Path(__file__).resolve().parents[3]


class PreviewPublicationTests(unittest.TestCase):
  def setUp(self):
    temporary = TemporaryDirectory()
    self.addCleanup(temporary.cleanup)
    self.root = Path(temporary.name)
    self.ipa = self.root / "VoiceRecorder.ipa"
    self.ipa.write_bytes(b"exported IPA fixture")
    cli = self.root / "tuist"
    cli.write_text("""#!/usr/bin/env python3
import json, os, sys
with open(os.environ["CALLS"], "a") as log:
  log.write(json.dumps(sys.argv[1:]) + "\\n")
if sys.argv[1] == os.environ.get("FAIL"):
  sys.exit(1)
if sys.argv[1] == "share":
  print(os.environ["RESPONSE"])
""")
    cli.chmod(0o755)
    self.calls = self.root / "calls"
    self.summary = self.root / "summary"

  def share(self, **env):
    return subprocess.run(["bash", ".mise/tools/adhoc/share.sh", str(self.ipa)], cwd=ROOT,
      env={**os.environ, "PATH": f"{self.root}:{os.environ['PATH']}", "CALLS": str(self.calls),
           "GITHUB_STEP_SUMMARY": str(self.summary), "TUIST_PREVIEW_PROJECT": "fixture/muapps",
           "RESPONSE": '{"url":"https://tuist.dev/fixture/muapps/previews/123"}', **env},
      capture_output=True, text=True)

  def test_sign_in_before_sharing_the_exported_ipa_and_return_the_real_link(self):
    result = self.share()
    self.assertEqual(result.returncode, 0, result.stderr)
    self.assertEqual([json.loads(line) for line in self.calls.read_text().splitlines()], [
      ["auth", "login"], ["share", str(self.ipa), "--path", ".mise/tools/adhoc", "--track", "adhoc", "--json"],
    ])
    self.assertEqual(self.summary.read_text().strip(), "[Install VoiceRecorder](https://tuist.dev/fixture/muapps/previews/123)")

  def test_refused_authentication_never_uploads(self):
    self.assertNotEqual(self.share(FAIL="auth").returncode, 0)
    self.assertEqual(self.calls.read_text().splitlines(), ['["auth", "login"]'])
    self.assertFalse(self.summary.exists())

  def test_missing_ipa_fails_before_authentication(self):
    self.ipa.unlink()
    self.assertNotEqual(self.share().returncode, 0)
    self.assertFalse(self.calls.exists())

  def test_failed_upload_or_missing_url_never_claims_success(self):
    for failure in ({"FAIL": "share"}, {"RESPONSE": "{}"}):
      with self.subTest(failure=failure):
        self.assertNotEqual(self.share(**failure).returncode, 0)
        self.assertFalse(self.summary.exists())
