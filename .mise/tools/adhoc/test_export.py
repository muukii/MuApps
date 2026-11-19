import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[3]


@unittest.skipUnless(sys.platform == "darwin", "Export options use macOS plutil")
class ExportTests(unittest.TestCase):
  def test_only_release_testing_ipa_leaves_the_export_directory(self):
    with tempfile.TemporaryDirectory() as temporary:
      root = Path(temporary)
      xcode = root / "xcodebuild"
      xcode.write_text("""#!/usr/bin/env python3
import os, pathlib, plistlib, sys
def value(flag):
  return pathlib.Path(sys.argv[sys.argv.index(flag) + 1])
assert sys.argv[1] == "-exportArchive"
options = plistlib.loads(value("-exportOptionsPlist").read_bytes())
assert options["method"] == "release-testing" and options["destination"] == "export"
assert options["signingStyle"] == "automatic" and options["teamID"]
assert options["manageAppVersionAndBuildNumber"] is False
key = value("-authenticationKeyPath")
assert key.stat().st_mode & 0o777 == 0o600
assert "MUAPPS_ASC_PRIVATE_KEY" not in os.environ
pathlib.Path(os.environ["KEY_LOCATION"]).write_text(str(key))
export = value("-exportPath")
export.mkdir()
(export / "DistributionSummary.plist").touch()
(export / "Example.ipa").write_bytes(b"fixture")
""")
      xcode.chmod(0o755)
      beautify = root / "xcbeautify"
      beautify.symlink_to("/bin/cat")
      key_location = root / "key-location"
      output = root / "ota/App.ipa"
      env = dict(os.environ, PATH=f"{root}:{os.environ['PATH']}", KEY_LOCATION=str(key_location),
                 MUAPPS_ASC_PRIVATE_KEY="fixture", MUAPPS_ASC_KEY_ID="fixture", MUAPPS_ASC_ISSUER_ID="fixture")
      subprocess.run(["bash", ".mise/tools/adhoc/export.sh", "App.xcarchive", str(output)],
                     cwd=ROOT, env=env, check=True)
      self.assertFalse(Path(key_location.read_text()).parent.exists())
      self.assertEqual(list(output.parent.iterdir()), [output])
      self.assertEqual(output.read_bytes(), b"fixture")
