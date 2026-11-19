import json
from html.parser import HTMLParser
from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from urllib.parse import parse_qs, unquote, urlsplit
from zipfile import ZipFile

from install_site import build_site


class Links(HTMLParser):
  def __init__(self):
    super().__init__()
    self.hrefs = []

  def handle_starttag(self, tag, attrs):
    if tag == "a":
      self.hrefs.append(dict(attrs)["href"])


class InstallSiteTests(unittest.TestCase):
  def setUp(self):
    temporary = TemporaryDirectory()
    self.addCleanup(temporary.cleanup)
    self.root = Path(temporary.name)
    self.ipas = self.root / "export"
    self.ipas.mkdir()
    self.schemes = list(json.loads(Path(__file__).with_name("schemes.json").read_text()))
    for scheme in self.schemes:
      info = {
        "CFBundleName": scheme,
        "CFBundleDisplayName": f"{scheme} & Co.",
        "CFBundleIdentifier": f"app.example.{scheme}",
        "CFBundleShortVersionString": "2.3",
        "CFBundleVersion": "42",
      }
      with ZipFile(self.ipas / f"{scheme}.ipa", "w") as ipa:
        ipa.writestr("Payload/Example.app/Info.plist", plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
        ipa.writestr("Payload/Example.app/PlugIns/Widget.appex/Info.plist", b"not the app plist")

  def test_each_install_link_reaches_its_manifest_and_exact_ipa(self):
    for i, base in enumerate(("https://example.test/MuApps", "https://install.example.test/")):
      site = self.root / str(i)
      build_site(base, self.ipas, site)
      prefix = base.rstrip("/") + "/"
      page = (site / "install.html").read_text()
      self.assertEqual((site / "index.html").read_text(), page)
      self.assertIn("&amp; Co.", page)
      self.assertIn("2.3 (42)", page)
      links = Links()
      links.feed(page)
      self.assertEqual(len(links.hrefs), len(self.schemes))
      for scheme, href in zip(self.schemes, links.hrefs):
        parts = urlsplit(href)
        self.assertEqual(parts.scheme, "itms-services")
        query = parse_qs(parts.query)
        self.assertEqual(query["action"], ["download-manifest"])
        manifest_url, = query["url"]
        self.assertTrue(manifest_url.startswith(prefix))
        manifest = site / unquote(manifest_url[len(prefix):])
        item, = plistlib.loads(manifest.read_bytes())["items"]
        self.assertEqual(item["metadata"]["bundle-identifier"], f"app.example.{scheme}")
        self.assertEqual(item["metadata"]["bundle-version"], "42")
        asset, = item["assets"]
        self.assertEqual(asset["kind"], "software-package")
        self.assertTrue(asset["url"].startswith(prefix))
        package = site / unquote(asset["url"][len(prefix):])
        self.assertEqual(package.read_bytes(), (self.ipas / f"{scheme}.ipa").read_bytes())

  def test_incomplete_exports_do_not_produce_an_install_page(self):
    (self.ipas / f"{self.schemes[-1]}.ipa").unlink()
    with self.assertRaises(FileNotFoundError):
      build_site("https://example.test", self.ipas, self.root / "site")
    self.assertFalse((self.root / "site/install.html").exists())

  def test_reject_insecure_hosting(self):
    with self.assertRaisesRegex(ValueError, "HTTPS"):
      build_site("http://example.test", self.ipas, self.root / "site")
