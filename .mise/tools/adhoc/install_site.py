"""Package exported Ad Hoc IPAs as a self-contained GitHub Pages site."""

import argparse
from html import escape
import json
from pathlib import Path
import plistlib
import re
import shutil
from urllib.parse import quote, urlencode, urlsplit
from zipfile import ZipFile


def build_site(base_url, ipas, site):
  base = urlsplit(base_url)
  if base.scheme != "https" or not base.netloc or base.query or base.fragment:
    raise ValueError("Expected an absolute HTTPS Pages base URL")

  site.mkdir()
  rows = []
  for scheme in json.loads(Path(__file__).with_name("schemes.json").read_text()):
    ipa = ipas / f"{scheme}.ipa"
    with ZipFile(ipa) as archive:
      info_path, = [p for p in archive.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", p)]
      info = plistlib.loads(archive.read(info_path))
    name = info.get("CFBundleDisplayName") or info["CFBundleName"]
    version = info["CFBundleShortVersionString"]
    build = info["CFBundleVersion"]
    metadata = {
      "kind": "software",
      "title": name,
      "bundle-identifier": info["CFBundleIdentifier"],
      "bundle-version": build,
    }
    folder = site / ipa.stem
    folder.mkdir()
    shutil.copyfile(ipa, folder / ipa.name)
    url = f"{base_url.rstrip('/')}/{quote(ipa.stem, safe='')}"
    asset = {"kind": "software-package", "url": f"{url}/{quote(ipa.name, safe='')}"}
    manifest = {"items": [{"assets": [asset], "metadata": metadata}]}
    (folder / "manifest.plist").write_bytes(plistlib.dumps(manifest))

    query = urlencode({"action": "download-manifest", "url": f"{url}/manifest.plist"})
    rows.append(
      f'<li><div><strong>{escape(name)}</strong><small>{escape(version)} ({escape(build)})</small></div>'
      f'<a href="itms-services://?{escape(query)}" aria-label="Install {escape(name)}">Install</a></li>'
    )

  template = Path(__file__).with_name("install.html").read_text()
  page = template.replace("<!-- apps -->", "\n".join(rows))
  for filename in ("index.html", "install.html"):
    (site / filename).write_text(page)


if __name__ == "__main__":
  parser = argparse.ArgumentParser(description=__doc__)
  parser.add_argument("base_url")
  parser.add_argument("ipas", type=Path)
  parser.add_argument("site", type=Path)
  args = parser.parse_args()
  build_site(args.base_url, args.ipas, args.site)
