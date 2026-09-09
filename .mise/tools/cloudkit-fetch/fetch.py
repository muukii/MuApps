#!/usr/bin/env python3
"""Fetch Tinycurve private CloudKit metadata through this Mac's iCloud account."""

import argparse
from datetime import datetime, timezone
import hashlib
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import sys


def command_output(command):
    """Capture local tool output without mixing it into the JSON result stream."""
    return subprocess.run(command, capture_output=True, check=True).stdout


def find_reference(environment, explicit_app):
    """Locate an existing signed native Tinycurve build for provisioning reuse."""
    if explicit_app:
        return explicit_app.expanduser().resolve()
    configurations = ["Debug", "DebugProduction"]
    if environment == "Production":
        configurations.reverse()
    derived_data = Path.home() / "Library/Developer/Xcode/DerivedData"
    for configuration in configurations:
        profiles = list(derived_data.glob(
            f"MuApps-*/Build/Products/{configuration}/Tinycurve.app/Contents/embedded.provisionprofile"
        ))
        if profiles:
            return max(profiles, key=lambda path: path.stat().st_mtime).parents[1]
    raise RuntimeError(
        "No signed native Tinycurve build found. Build the Tinycurve scheme for My Mac "
        "in Xcode first, or pass --app /path/to/Tinycurve.app."
    )


def main():
    parser = argparse.ArgumentParser(prog="mise cloudkit-fetch", description=__doc__)
    parser.add_argument("-e", "--environment", choices=["development", "production"],
                        default="development", help="CloudKit environment (default: development)")
    parser.add_argument("--zone", help="Fetch one existing zone instead of all custom zones")
    parser.add_argument("--limit", type=int, default=20, metavar="1..200",
                        help="Changes per zone per page (default: 20)")
    parser.add_argument("--all-pages", action="store_true", help="Follow each zone's remaining pages")
    parser.add_argument("--app", type=Path, help="Signed native Tinycurve.app outside default DerivedData")
    args = parser.parse_args()
    if not 1 <= args.limit <= 200:
        parser.error("--limit must be between 1 and 200.")
    if platform.system() != "Darwin":
        parser.error("Native CloudKit fetching requires macOS and Xcode.")

    source_root = Path(__file__).resolve().parent
    environment = args.environment.capitalize()
    reference = find_reference(environment, args.app)
    profile_path = reference / "Contents/embedded.provisionprofile"
    profile_bytes = profile_path.read_bytes()
    profile = plistlib.loads(command_output(["security", "cms", "-D", "-i", str(profile_path)]))
    if profile["ExpirationDate"].replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc):
        raise RuntimeError(f"Provisioning profile expired. Rebuild the native app: {reference}")
    permitted_environments = profile["Entitlements"].get("com.apple.developer.icloud-container-environment", [])
    if permitted_environments != "*" and environment not in permitted_environments:
        raise RuntimeError(f"The app's provisioning profile does not authorize {environment} CloudKit.")

    info = plistlib.loads((reference / "Contents/Info.plist").read_bytes())
    existing = plistlib.loads(command_output([
        "codesign", "--display", "--entitlements", "-", "--xml", str(reference)
    ]))
    if (info.get("CFBundleIdentifier") != "app.muukii.journal"
            or "iCloud.app.muukii.journal" not in existing.get("com.apple.developer.icloud-container-identifiers", [])):
        raise RuntimeError("--app must be a native Tinycurve app authorized for iCloud.app.muukii.journal.")

    # Certificate fingerprints select an existing local private key authorized
    # by the profile. No certificate hash or user-specific path is hardcoded.
    permitted_identities = {hashlib.sha1(cert).hexdigest().upper() for cert in profile["DeveloperCertificates"]}
    identities = command_output(["security", "find-identity", "-v", "-p", "codesigning"]).decode()
    identity = next((value for value in re.findall(r'^\s*\d+\) ([A-F0-9]{40}) ', identities, re.MULTILINE)
                     if value in permitted_identities), None)
    if identity is None:
        raise RuntimeError("No valid local signing identity matches the native app's provisioning profile.")

    # Reuse CloudKit authorization without the app's camera, photos, location,
    # push, app-group, or debugger permissions.
    entitlement_keys = [
        "com.apple.application-identifier",
        "com.apple.developer.team-identifier",
        "com.apple.developer.icloud-container-identifiers",
        "com.apple.developer.icloud-services",
        "com.apple.security.app-sandbox",
        "com.apple.security.network.client",
    ]
    entitlements = {key: existing[key] for key in entitlement_keys}
    entitlements["com.apple.developer.icloud-container-environment"] = environment
    entitlement_bytes = plistlib.dumps(entitlements)
    architecture = platform.machine()
    source = source_root / "CloudKitFetch.swift"
    compiler = Path(command_output(["xcrun", "--find", "swiftc"]).decode().strip())
    sdk = command_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"]).decode().strip()
    build_key = hashlib.sha256(b"\0".join([
        source.read_bytes(), Path(__file__).read_bytes(), profile_bytes, entitlement_bytes,
        identity.encode(), architecture.encode(), str(compiler).encode(), sdk.encode(),
        str(compiler.stat().st_mtime_ns).encode(),
    ])).hexdigest()

    cache = source_root.parents[2] / ".tmp/cloudkit-fetch" / environment
    app = cache / "TinycurveCloudKitFetch.app"
    executable = app / "Contents/MacOS/TinycurveCloudKitFetch"
    stamp = cache / "build-key"
    if not executable.is_file() or not stamp.is_file() or stamp.read_text() != build_key:
        print(f"Building signed {environment} CloudKit fetch tool...", file=sys.stderr)
        cache.mkdir(parents=True, exist_ok=True)
        stamp.unlink(missing_ok=True)
        executable.parent.mkdir(parents=True, exist_ok=True)
        bundle_info = {
            "CFBundleIdentifier": "app.muukii.journal",
            "CFBundleExecutable": executable.name,
            "CFBundleName": "Tinycurve CloudKit Fetch",
            "CFBundlePackageType": "APPL",
            "CFBundleVersion": "1",
            "LSUIElement": True,
            "CloudKitEnvironment": environment,
        }
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps(bundle_info))
        shutil.copy2(profile_path, app / "Contents/embedded.provisionprofile")
        entitlement_path = cache / "entitlements.plist"
        entitlement_path.write_bytes(entitlement_bytes)
        subprocess.run([
            str(compiler), "-sdk", sdk, "-swift-version", "6", "-warnings-as-errors", "-parse-as-library",
            "-target", f"{architecture}-apple-macos14.0", "-framework", "CloudKit", "-framework", "Foundation",
            str(source), "-o", str(executable),
        ], check=True)
        subprocess.run([
            "codesign", "--force", "--sign", identity, "--options", "runtime", "--timestamp=none",
            "--entitlements", str(entitlement_path), str(app),
        ], check=True)
        subprocess.run(["codesign", "--verify", "--strict", str(app)], check=True)
        stamp.write_text(build_key)
    else:
        subprocess.run(["codesign", "--verify", "--strict", str(app)], check=True)

    command = [str(executable), "--limit", str(args.limit)]
    if args.zone:
        command += ["--zone", args.zone]
    if args.all_pages:
        command += ["--all-pages"]
    try:
        return subprocess.run(command, timeout=120).returncode
    except subprocess.TimeoutExpired:
        print("Native fetch exceeded 120 seconds; its process was stopped.", file=sys.stderr)
        return 124


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(f"cloudkit-fetch: {error}", file=sys.stderr)
        sys.exit(1)
