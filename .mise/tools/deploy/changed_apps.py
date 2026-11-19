"""Select release apps from a complete push diff, or check a queued app revision."""

import argparse
import json
from pathlib import Path, PurePosixPath
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[3]


def within(path, directory):
  return path == directory or path.startswith(directory + "/")


def select_apps(catalog, paths):
  selected = []
  for app in catalog["apps"]:
    directory = str(PurePosixPath(app["project_path"]).parent)
    dependencies = app.get("dependency_paths", [])
    for path in paths:
      file = PurePosixPath(path)
      if within(path, directory):
        relative = file.relative_to(directory)
        if relative.parts and relative.parts[0] in ("Tests", "UITests", "docs"):
          continue
        if str(relative) in ("README.md", "AGENTS.md", "AGENT.md", "CLAUDE.md"):
          continue
        selected.append(app["name"])
        break
      if file.suffix.lower() == ".md":
        continue
      if (
        path in ("Tuist.swift", "Workspace.swift", "mise.toml")
        or within(path, "Tuist")
        or any(within(path, dependency) for dependency in dependencies)
        or (
          path == "Shared/Project.swift"
          and any(within(dependency, "Shared") for dependency in dependencies)
        )
      ):
        selected.append(app["name"])
        break
  return selected


def select_adhoc_schemes(catalog, paths):
  schemes = json.loads((ROOT / ".mise/tools/adhoc/schemes.json").read_text())
  shared = {app["scheme"]: app for app in catalog["apps"]}
  apps = [{**(config or shared[scheme]), "name": scheme} for scheme, config in schemes.items()]
  if set(paths).intersection({
    ".github/workflows/deploy-adhoc-ota.yml",
    ".mise/appstore-apps.json",
    ".mise/tools/adhoc/schemes.json", ".mise/tools/adhoc/install.html",
    ".mise/tools/adhoc/install_site.py", ".mise/tools/adhoc/export.sh",
    ".mise/tools/deploy/archive.sh", ".mise/tools/deploy/entitlements.py",
    ".mise/tools/deploy/package-access.sh",
  }):
    return list(schemes)
  return select_apps({"apps": apps}, paths)


def changed_paths(before, after):
  if before == "0" * 40:
    before = subprocess.check_output(
      ["git", "hash-object", "-t", "tree", "--stdin"], input=b"", cwd=ROOT
    ).decode().strip()
  result = subprocess.check_output(
    ["git", "diff", "--name-only", "--no-renames", "-z", before, after, "--"], cwd=ROOT
  )
  return result.decode("utf-8", "surrogateescape").rstrip("\0").split("\0") if result else []


def main():
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument("before")
  parser.add_argument("after")
  mode = parser.add_mutually_exclusive_group()
  mode.add_argument("--adhoc", action="store_true", help="Select affected Ad Hoc schemes instead of ASC apps")
  mode.add_argument(
    "--is-superseded", metavar="APP",
    help="Report whether newer changes affect APP, or APP is no longer in the catalog",
  )
  args = parser.parse_args()
  try:
    catalog = json.loads((ROOT / ".mise/appstore-apps.json").read_text())
    select = select_adhoc_schemes if args.adhoc else select_apps
    apps = select(catalog, changed_paths(args.before, args.after))
    if args.is_superseded:
      apps = (
        args.is_superseded in apps
        or args.is_superseded not in [app["name"] for app in catalog["apps"]]
      )
    print(json.dumps(apps, ensure_ascii=False, separators=(",", ":")))
  except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
    print(f"error: cannot select deployment apps: {error}", file=sys.stderr)
    return 1
  return 0


if __name__ == "__main__":
  sys.exit(main())
