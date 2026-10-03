"""Regression coverage for deployment entitlement expansion and signing."""

import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest

import entitlements


class EntitlementResolutionTests(unittest.TestCase):
    """Exercise the boundary between source plists and Xcode target settings."""

    def test_expands_nested_values_without_changing_plist_types(self):
        source = {
            "aps-environment": "$(APS_ENVIRONMENT)",
            "com.apple.security.application-groups": ["${GROUP_PREFIX}.journal"],
            "nested": {"enabled": True, "count": 2, "data": b"raw"},
        }
        result = entitlements.expand(source, {
            "APS_ENVIRONMENT": "$(PUSH_ENVIRONMENT)",
            "PUSH_ENVIRONMENT": "production",
            "GROUP_PREFIX": "group.app.muukii",
        })
        self.assertEqual(result["aps-environment"], "production")
        self.assertEqual(result["com.apple.security.application-groups"], ["group.app.muukii.journal"])
        self.assertEqual(result["nested"], source["nested"])

    def test_missing_nested_and_cyclic_settings_fail(self):
        cases = [
            ("$(APS_ENVIRONMENT)", {}),
            ("$(APS_ENVIRONMENT)", {"APS_ENVIRONMENT": "${MISSING}"}),
            ("$(FIRST)", {"FIRST": "$(SECOND)", "SECOND": "${FIRST}"}),
            ("$(UNFINISHED", {}),
        ]
        for value, settings in cases:
            with self.subTest(value=value, settings=settings), self.assertRaises(ValueError):
                entitlements.expand({"nested": [value]}, settings)

    def test_invalid_push_environment_fails(self):
        for key in entitlements.PUSH_KEYS:
            for value in ("", "Production", "$(APS_ENVIRONMENT)"):
                with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                    entitlements.validate({key: value})

    def test_resolution_uses_the_exact_target_and_preserves_source(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "override.entitlements"
            original = plistlib.dumps({"aps-environment": "$(APS_ENVIRONMENT)"})
            source.write_bytes(original)
            settings = root / "settings.json"
            settings.write_text(json.dumps([
                {"target": "App", "buildSettings": {"APS_ENVIRONMENT": "production"}},
                {"target": "Extension", "buildSettings": {"APS_ENVIRONMENT": "development"}},
            ]))
            output = root / "resolved.entitlements"
            entitlements.resolve(source, settings, "Extension", output)
            self.assertEqual(plistlib.loads(output.read_bytes()), {"aps-environment": "development"})
            self.assertEqual(source.read_bytes(), original)
            with self.assertRaises(ValueError):
                entitlements.resolve(source, settings, "Missing", output)
            settings.write_text(json.dumps([
                {"target": "App", "buildSettings": {}},
                {"target": "App", "buildSettings": {}},
            ]))
            with self.assertRaises(ValueError):
                entitlements.resolve(source, settings, "App", output)


@unittest.skipUnless(sys.platform == "darwin" and shutil.which("clang"), "Requires macOS signing tools")
class SignedEntitlementTests(unittest.TestCase):
    """Read a real ad-hoc app signature, including the missing-push regression."""

    def test_codesign_preserves_resolved_ios_and_macos_entitlements(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            app = root / "Fixture.app"
            contents = app / "Contents"
            executable = contents / "MacOS" / "Fixture"
            executable.parent.mkdir(parents=True)
            (contents / "Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "app.muukii.deploy-entitlement-test",
                "CFBundleExecutable": "Fixture",
                "CFBundlePackageType": "APPL",
            }))
            subprocess.run(["clang", "-x", "c", "-o", str(executable), "-"],
                           input=b"int main(void) { return 0; }", check=True, capture_output=True)
            expected = root / "expected.plist"
            for key in entitlements.PUSH_KEYS:
                with self.subTest(key=key):
                    expected.write_bytes(plistlib.dumps({key: "production"}))
                    subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements",
                                    str(expected), str(app)], check=True, capture_output=True)
                    entitlements.verify(app, expected)
                    stripped = root / "stripped.plist"
                    stripped.write_bytes(plistlib.dumps({}))
                    subprocess.run(["codesign", "--force", "--sign", "-", "--entitlements",
                                    str(stripped), str(app)], check=True, capture_output=True)
                    with self.assertRaisesRegex(ValueError, "changed or disappeared"):
                        entitlements.verify(app, expected)


if __name__ == "__main__":
    unittest.main()
