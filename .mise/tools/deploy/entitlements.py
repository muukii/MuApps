#!/usr/bin/env python3
"""Resolve Xcode entitlement variables and check the signed archive contract.

The deploy task archives without signing, then signs with codesign directly.
Unlike Xcode, codesign does not expand build settings in an entitlement plist.
Only settings reported for the exact target/configuration/SDK may supply values.
"""

import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys


VARIABLE = re.compile(r"\$\(([^()]+)\)|\$\{([^{}]+)\}")
PUSH_KEYS = ("aps-environment", "com.apple.developer.aps-environment")


def expand(value, settings, stack=()):
    """Expand plist strings recursively, preserving all other plist types."""
    if isinstance(value, dict):
        return {key: expand(item, settings, stack) for key, item in value.items()}
    if isinstance(value, list):
        return [expand(item, settings, stack) for item in value]
    if not isinstance(value, str):
        return value

    def replacement(match):
        name = match.group(1) or match.group(2)
        if name in stack:
            raise ValueError(f"Cyclic entitlement build setting: {' -> '.join((*stack, name))}")
        if name not in settings or not isinstance(settings[name], str):
            raise ValueError(f"Missing entitlement build setting: {name}")
        return expand(settings[name], settings, (*stack, name))

    resolved = VARIABLE.sub(replacement, value)
    if "$(" in resolved or "${" in resolved:
        raise ValueError(f"Unresolved entitlement build setting: {resolved}")
    return resolved


def validate(entitlements):
    """Reject values that Xcode's distribution signing could silently drop."""
    if not isinstance(entitlements, dict):
        raise ValueError("Entitlements must be a plist dictionary")
    # Also checks nested values for variables when validating an existing signature.
    expand(entitlements, {})
    for key in PUSH_KEYS:
        if key in entitlements and entitlements[key] not in ("development", "production"):
            raise ValueError(f"{key} must be development or production")


def resolve(source, settings_path, target, output):
    """Write resolved entitlements from exactly one Xcode target's settings."""
    entries = json.loads(settings_path.read_text())
    matches = [item["buildSettings"] for item in entries if item.get("target") == target]
    if len(matches) != 1:
        raise ValueError(f"Expected one build-settings entry for {target}; found {len(matches)}")
    entitlements = expand(plistlib.loads(source.read_bytes()), matches[0])
    validate(entitlements)
    output.write_bytes(plistlib.dumps(entitlements))


def verify(product, expected_path):
    """Verify that codesign preserved every resolved entitlement key and value."""
    expected = plistlib.loads(expected_path.read_bytes())
    validate(expected)
    result = subprocess.run(
        ["codesign", "--display", "--entitlements", "-", "--xml", str(product)],
        check=True, capture_output=True,
    )
    try:
        actual = plistlib.loads(result.stdout)
    except plistlib.InvalidFileException as error:
        raise ValueError(f"Cannot read signed entitlements for {product}") from error
    validate(actual)
    for key, value in expected.items():
        if key not in actual or actual[key] != value:
            raise ValueError(f"Signed entitlement changed or disappeared: {key} ({product})")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    resolving = commands.add_parser("resolve")
    resolving.add_argument("--source", required=True, type=Path)
    resolving.add_argument("--settings", required=True, type=Path)
    resolving.add_argument("--target", required=True)
    resolving.add_argument("--output", required=True, type=Path)
    verifying = commands.add_parser("verify")
    verifying.add_argument("--product", required=True, type=Path)
    verifying.add_argument("--expected", required=True, type=Path)
    args = parser.parse_args()
    try:
        if args.command == "resolve":
            resolve(args.source, args.settings, args.target, args.output)
        else:
            verify(args.product, args.expected)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"error: {error}\n")


if __name__ == "__main__":
    main()
