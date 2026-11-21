# Install a MuApps Ad Hoc preview

MuApps distributes its five signed iOS IPAs through [Tuist Previews](https://docs.tuist.dev/en/guides/features/previews/xcode). GitHub Actions builds the apps; Tuist hosts the installs. There is no GitHub Pages or TestFlight fallback.

## Before merging the cutover

1. In the Tuist project identified by `fullHandle` in the repository's [Tuist.swift](../Tuist.swift), set the **default preview visibility to private** and grant testers project access. Preview visibility is controlled on Tuist, not by the workflow; an IPA contains its embedded provisioning profile and registered device IDs.
2. Confirm the [Tuist GitHub App links that project](https://docs.tuist.dev/en/guides/integrations/gitforge/github) to `muukii/MuApps`. The publisher runs from the checkout root and uses [GitHub OIDC](https://docs.tuist.dev/en/guides/server/authentication#oidc-tokens); no duplicate project variable or long-lived Tuist token is needed.
3. Register the devices in the Apple Developer team. Keep the existing `ASC_TEAM_KEY_ID`, `ASC_TEAM_ISSUER_ID`, `ASC_TEAM_KEY_CONTENT`, and `SWIFT_PACKAGE_READ_TOKEN` secrets. Tuist hosts the signed IPA; it does not sign it or add devices to the Ad Hoc profile.
4. Stop any in-flight legacy Pages publishes. If a site was deployed, [unpublish it](https://docs.github.com/en/pages/getting-started-with-github-pages/unpublishing-a-github-pages-site) in [Settings → Pages](https://github.com/muukii/MuApps/settings/pages) and verify the old manifest and IPA URLs no longer download. Removing the workflow does **not** revoke an existing deployment; do not rerun pre-cutover workflows. There is no redirect from the old install page.

The root Tuist configuration is shared build input: changing it on `main` selects both the Ad Hoc and App Store Connect pipelines. Generating the workspace does not require signing in to Tuist; publishing previews does.

## Publish and install

The cutover itself is a qualifying change. After a qualifying push to `main`, [Deploy changed apps](https://github.com/muukii/MuApps/actions/workflows/deploy-changed-apps.yml) checks the tooling and exports Verse, Tinycurve (Journal), AmbientLight, Färg, and VoiceRecorder. Only after **all five exports succeed** does it share each IPA on Tuist's `adhoc` track. Actions stages IPAs as artifacts for seven days for failed-job retries. Repository readers can download these independently of Tuist; the workflow refuses to stage them in a public repository.

Open the app's **Install** link in the Actions run summary on a registered iPhone or iPad, sign in to Tuist, and confirm installation. Testers can also find builds by app and track in Tuist. On first publication verify that a signed-out browser has no access and a project member with a registered device can install and launch the expected build.

App code, resources, listed dependencies, and shared build configuration follow the [ASC selection rules](APPSTORE_DEPLOYMENT.md#automatic-uploads-from-main). VoiceRecorder and its shared UI dependency also qualify, as do changes to the signing catalog, Ad Hoc scheme list, publisher/configuration, exporter, and shared archive/signing helpers. Docs, app-local tests, experiments, and ASC-only tooling do not trigger Ad Hoc builds. A manual run of [Publish Ad Hoc previews to Tuist](https://github.com/muukii/MuApps/actions/workflows/deploy-adhoc-ota.yml) on `main` builds all five without triggering ASC uploads.

## Retry

Uploads are independent: a Tuist failure may leave only some new previews visible. Choose **Re-run failed jobs** to retry the failed apps without resending successful ones. Queued builds and retries skip revisions superseded by newer qualifying changes on `main`. If artifacts expired, Tuist already accepted an upload, or a pending run was replaced, start a **new manual run on main**. A fresh dispatch has a distinct build version even for the same commit.

For an OIDC failure, verify the project-to-repository connection. For a missing preview, check the project, track, and tester's access. For a failed installation, confirm the device UDID is in the exported profile and its OS meets the app's requirements.
