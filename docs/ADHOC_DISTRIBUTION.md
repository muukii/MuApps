# Install a MuApps Ad Hoc preview

MuApps distributes its five signed iOS IPAs through [Tuist Previews](https://docs.tuist.dev/en/guides/features/previews/xcode). GitHub Actions builds the apps; Tuist hosts the installs. There is no GitHub Pages or TestFlight fallback.

## Before merging the cutover

1. In the Tuist project identified by `fullHandle` in the repository's [Tuist.swift](../Tuist.swift), set the **default preview visibility to private** and grant testers project access. Preview visibility is controlled on Tuist, not by the workflow; an IPA contains its embedded provisioning profile and registered device IDs.
2. Confirm the [Tuist GitHub App links that project](https://docs.tuist.dev/en/guides/integrations/gitforge/github) to `muukii/MuApps`. The publisher runs from the checkout root and uses [GitHub OIDC](https://docs.tuist.dev/en/guides/server/authentication#oidc-tokens); no duplicate project variable or long-lived Tuist token is needed.
3. Register the devices in the Apple Developer team. Keep the existing `ASC_TEAM_KEY_ID`, `ASC_TEAM_ISSUER_ID`, and `ASC_TEAM_KEY_CONTENT` secrets. Tuist hosts the signed IPA; it does not sign it or add devices to the Ad Hoc profile.
4. Stop any in-flight legacy Pages publishes. If a site was deployed, [unpublish it](https://docs.github.com/en/pages/getting-started-with-github-pages/unpublishing-a-github-pages-site) in [Settings → Pages](https://github.com/muukii/MuApps/settings/pages) and verify the old manifest and IPA URLs no longer download. Removing the workflow does **not** revoke an existing deployment; do not rerun pre-cutover workflows. There is no redirect from the old install page.

The root Tuist configuration is shared build input: changing it on `main` selects both the Ad Hoc and App Store Connect pipelines. Generating the workspace does not require signing in to Tuist; publishing previews does.

## Publish and install

The cutover itself is a qualifying change. After a qualifying push to `main`, [Deploy changed apps](https://github.com/muukii/MuApps/actions/workflows/deploy-changed-apps.yml) checks the tooling and exports Verse, Tinycurve (Journal), AmbientLight, Färg, and VoiceRecorder. Only after **all five exports succeed** does it share each IPA on Tuist's `adhoc` track. Actions stages IPAs as artifacts for seven days for failed-job retries. Repository readers can download these independently of Tuist; the workflow refuses to stage them in a public repository.

Open the app's **Install** link in the Actions run summary on a registered iPhone or iPad, sign in to Tuist, and confirm installation. Testers can also find builds by app and track in Tuist. On first publication verify that a signed-out browser has no access and a project member with a registered device can install and launch the expected build.

App code, resources, listed dependencies, and shared build configuration follow the [ASC selection rules](APPSTORE_DEPLOYMENT.md#automatic-uploads-from-main). VoiceRecorder and its shared UI dependency also qualify, as do changes to the signing catalog, Ad Hoc scheme list, publisher/configuration, exporter, and shared archive/signing helpers. Docs, app-local tests, experiments, and ASC-only tooling do not trigger Ad Hoc builds. A manual run of [Publish Ad Hoc previews to Tuist](https://github.com/muukii/MuApps/actions/workflows/deploy-adhoc-ota.yml) on `main` builds all five without triggering ASC uploads.

## Publish from a Mac

Use a clean, full clone with submodules initialized, Xcode 27.2 selected, and
the [local Apple signing credentials](APPSTORE_DEPLOYMENT.md#local-invocation).
Confirm that the connected Tuist project is private and your account can share previews.

```sh
mise install
mise exec -- tuist auth login
mise publish --dry-run    # offline list of apps, platforms and destinations
mise publish              # confirm once, then publish both catalogs
```

Use `mise publish --only tuist` for just the five Ad Hoc apps or
`mise publish --only asc` for just App Store Connect. Use `--yes` for an
unattended run. No GitHub workflow or OIDC token is needed. Do not run an
overlapping local or CI deployment of the same commit.

The command keeps signed IPAs in the private run directory it prints under
`build/adhoc/`. It uses the first-parent commit count as the Ad Hoc build
number; rebuilding the same commit is not a new version. If an Ad Hoc archive
or export fails, a combined run uploads nothing. App Store Connect builds are
prepared per app after the Tuist shares; an ASC failure cannot undo earlier
uploads. Once all IPAs are ready, each Tuist share prints its install
link; an upload failure does not stop the other apps, but the command exits
nonzero. From the **same checkout and commit**, retry only a failed share with
`mise exec -- tuist share "/absolute/path/to/App.ipa" --track adhoc`. Tuist
may reuse the preview for the same commit. Keep IPAs private and remove the
run directory once retries are no longer needed. For a partial ASC upload,
use `mise deploy <app> --platform iOS|macOS` for the missing platform rather
than uploading every app again.

## Retry

Uploads are independent: a Tuist failure may leave only some new previews visible. Choose **Re-run failed jobs** to retry the failed apps without resending successful ones. Queued builds and retries skip revisions superseded by newer qualifying changes on `main`. If artifacts expired, Tuist already accepted an upload, or a pending run was replaced, start a **new manual run on main**. A fresh dispatch has a distinct build version even for the same commit.

For an OIDC failure, verify the project-to-repository connection. For a missing preview, check the project, track, and tester's access. For a failed installation, confirm the device UDID is in the exported profile and its OS meets the app's requirements.
