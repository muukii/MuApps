# Install a MuApps Ad Hoc build

1. In [Settings → Pages](https://github.com/muukii/MuApps/settings/pages), choose **GitHub Actions** as the source. The plan must support Pages for this repository. This workflow owns the entire Pages site.
2. Confirm this visibility **before merging**: the manifest and signed IPA must be downloadable over HTTPS **without a GitHub login**. Anyone with the URL can download an IPA, including its embedded provisioning profile and registered device IDs. Device registration restricts installation, not downloads.
3. Register the test device in the Apple Developer team. Use the same three `ASC_TEAM_*` secrets and `SWIFT_PACKAGE_READ_TOKEN` as [App Store Connect deployments](APPSTORE_DEPLOYMENT.md#private-swift-package-access). The team key must support automatic signing and Ad Hoc profile provisioning for the apps and their extensions.
4. A qualifying push to `main` publishes automatically through [Deploy changed apps](https://github.com/muukii/MuApps/actions/workflows/deploy-changed-apps.yml). Wait for **Publish complete site**. To bootstrap or retry just the site, choose **Run workflow → main** in [Publish Ad Hoc install page](https://github.com/muukii/MuApps/actions/workflows/deploy-adhoc-ota.yml). This manual action never uploads to TestFlight.
5. Open the **github-pages** deployment URL in Safari on the registered device (the old `/MuApps/install.html` path also works on the default Pages domain). Tap **Install**, confirm the system prompt, then launch the app from the Home Screen and check the version/build.

The push trigger uses the same [app, dependency, and Tuist path rules](APPSTORE_DEPLOYMENT.md#automatic-uploads-from-main) as ASC, plus VoiceRecorder and its `Shared/MuDesignSystem` dependency. Changes to the OTA workflow, scheme list, page template/generator, exporter, or shared archive/entitlement/package-access helpers also refresh the site. Edits to the ASC catalog refresh the site because it supplies the signing team and four schemes' path rules. OTA-only entries declare their paths in the Ad Hoc scheme list. Documentation, app-local tests, experiments, and ASC-only tooling do not publish.

Site builds are serialized. A queued run skips its revision if a newer qualifying change is already on `main`; a docs-only push does not displace a qualified build. If GitHub replaces a pending run and the latest build is missing, dispatch a fresh run on `main`.

Each run replaces the complete site only after every configured scheme exports.
If a job fails, the previous deployment remains in place; rerun failed jobs or
start a new run if the intermediate IPA artifacts have expired. The live site
does not depend on their retention period. For a failed installation, check
that the manifest and IPA are reachable without authentication, the device's
UDID is in the current profile, and the device OS meets the app's requirements.
