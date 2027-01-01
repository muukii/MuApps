# App Store Connect deployment

## GitHub Actions

### Automatic uploads from main

Each app has a separate **Deploy · App** workflow on pushes to `main`.
The workflows call [deploy-app.yml](../.github/workflows/deploy-app.yml)
with the scheme and optional ASC catalog name. Add one entry workflow per
new scheme. Each run compares the
entire push's before/after revisions locally, including deletions and both sides
of renames; GitHub's changed-path filter limit does not truncate the selection.
Only apps in `.mise/appstore-apps.json` are eligible:

- App-local code, resources, entitlements, and project/version settings select
  that app. The selector skips app-level `Tests/`, `UITests/`, `docs/`,
  `metadata/`, `Tools/`, and top-level Markdown files. Markdown bundled in resources still counts.
- Each app's `dependency_paths` lists the shared module and local-package paths
  that also select it. A submodule pointer change selects its listed consumers.
  Keep these paths synchronized when adding or changing dependencies. This is
  an explicit deployment policy, not a Swift/Tuist manifest parser.
- `Shared/Project.swift` selects apps with a `Shared/` dependency. `Tuist/`,
  `Tuist.swift`, `Workspace.swift`, and `mise.toml` conservatively select every
  catalog app because they configure the shared build/toolchain. Markdown
  documentation in shared/Tuist paths does not select their consumers.
- Experiments, `Apps/<App>/web/`, `Apps/<App>/android/`, non-catalog apps, repository documentation, deployment tooling,
  workflow configuration, and catalog-only edits do not initiate uploads. Use
  the manual workflow to bootstrap a catalog entry or retry a tooling fix.

Each run shares one Linux checkout between both selectors. An unaffected
app finishes with skipped distribution jobs, so a green run alone does not
confirm an upload. Selected apps call `Deploy to App Store Connect` with
`dry-run: false` and `platform: all`. Tuist previews run in parallel.
Deployment tooling tests can be run locally with
`python3 -m unittest discover -s .mise/tools/deploy` and
`python3 -m unittest discover -s .mise/tools/adhoc`.

The uploaded source is the triggering push revision, not whichever commit is
current when the runner starts. Same-app manual/automatic invocations share a
concurrency group and never interrupt an active upload. GitHub may replace a
pending invocation and does not guarantee execution order. After acquiring the
group, an automatic invocation checks current `main` and skips if newer changes
affect that app or remove it from the catalog. A later unrelated app change
does not discard the earlier app's deployment. If a newer deployment fails,
retry the latest `main` manually; skipped or failed uploads are not retried
automatically. Missing Git history or selection failures stop rather than
silently skip or deploy every app.

Automatic uploads reuse the repository Secrets below; no personal Actions
dispatch token is needed. Configure them before merging app changes. This
uploads builds to App Store Connect for TestFlight processing, then gives them to
the external TestFlight groups described below. It does not submit for App Review
or publish publicly.

### External TestFlight groups

`testflight_external_groups` in `.mise/appstore-apps.json` lists the external
groups that receive every build of an app, by their exact names in App Store
Connect. An app without this setting is never distributed externally:

```json
"testflight_external_groups": ["External"]
```

After a live upload from `main`, automatic or manual, `Deploy to App Store Connect`
calls [distribute-testflight.yml](../.github/workflows/distribute-testflight.yml).
It runs on Linux, so waiting for Apple does not occupy a macOS runner or block the
app's next upload. Uploads from other branches are not distributed. For each
uploaded platform, it

1. finds exactly one external group for each configured name, or stops;
2. waits up to 60 minutes for Apple to process that exact version and build;
3. attaches the groups and, if the build needs it, submits it for beta review.

Apple reviews the first build of a version before testers can install it. Later
builds of that version are submitted too, and usually pass without a full review.
Apple reviews only one build of a version at a time. A build uploaded meanwhile is
**not distributed**: the run ends with a warning instead of an error, and the next
upload after the review is distributed normally. To send the waiting build itself,
run the workflow below once the review has finished.

Every selected build is distributed, including those selected by a shared change
such as `Tuist/` or `mise.toml`. The workflow leaves each build's automatic tester
notification setting as Apple set it and reports it in the run summary.

External testing also needs, once per app, the TestFlight Test Information (beta
description, feedback email, and review contact) in App Store Connect. The team
key must be allowed to manage TestFlight; a key that can only upload builds cannot
assign groups. Export compliance is declared by `ITSAppUsesNonExemptEncryption` in
each app.

To check a build or to retry, open
[Distribute to TestFlight](https://github.com/muukii/MuApps/actions/workflows/distribute-testflight.yml),
and enter the app, platform, version, and build number. **dry-run** is checked by
default and changes nothing. Repeating a finished distribution also changes nothing.

### Manual validation and retries

Open
[Deploy to App Store Connect](https://github.com/muukii/MuApps/actions/workflows/deploy-appstoreconnect.yml)
and choose **Run workflow**:

1. Choose the branch and one app: Verse, Journal (Tinycurve), AmbientLight, or Färg.
2. Leave **platform** at `all`, or select one configured platform. For Verse and
   Journal, `all` deploys both iOS and native macOS builds. For AmbientLight it
   deploys iOS and tvOS builds.
3. Run with **dry-run** checked first. This contacts Apple to resolve the app,
   select its preparing or next version, and obtain the next build number. It
   reports any version that would be created without changing App Store Connect,
   building, uploading, or verifying signing/provisioning permissions.
4. Uncheck **dry-run** and run again to create missing preparing versions, archive,
   and upload to App Store Connect.

Manual runs continue to select one explicit app and are not supersession-checked.
Use the latest `main` for retries unless intentionally deploying another revision.
The workflow does not submit for App Review or publish a public release.
For a partial platform failure, retry only that platform; uploads are not atomic.
A failed run distributes nothing, so distribute the platforms that did upload with
the TestFlight workflow above.

### Existing repository Secrets

The names reuse the previous App Store Connect workflow. Confirm they are still
configured in [Actions Secrets](https://github.com/muukii/MuApps/settings/secrets/actions):

| Secret | Value |
| --- | --- |
| `ASC_TEAM_KEY_ID` | Team API key's 10-character Key ID |
| `ASC_TEAM_ISSUER_ID` | Team API key's UUID Issuer ID |
| `ASC_TEAM_KEY_CONTENT` | Complete raw `.p8` PEM, including header/footer and line breaks; not base64 |

The Apple Developer Team ID comes from `.mise/appstore-apps.json`; the old
`TEAM_ID` Secret is not needed. Environment-only Secrets are not read: this workflow
does not select a GitHub Environment. Organization Secrets must allow this repository.

Xcode exports with automatic signing and App Store Connect API authentication.
The Team API key must have access to the app and to the signing/provisioning
resources needed by every app and extension. The team must permit cloud-managed
distribution signing; the workflow does not import a distribution certificate or
provisioning profiles. See Apple's [cloud-managed certificates documentation](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/).
An App Store Connect app record and its identifiers/capabilities must already be
configured. Successful dry-run validation establishes read access, not signing or
upload permissions.

Deployment selects Xcode 27.2 explicitly on GitHub's
[`xcode-27` runner](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md).
Local workspace generation and `mise publish` also accept Xcode 27.3. Tuist, xcbeautify and
[ASC CLI](https://github.com/rorkai/App-Store-Connect-CLI) are pinned in `mise.toml`.
Submodules are checked out recursively. Local Debug and DebugProduction builds
include LookInsideServer by default. Release excludes the framework. Distribution
uses `TUIST_INCLUDE_LOOKINSIDE=false tuist generate --no-open` to omit the dependency
entirely and also disables Tinycurve's Reveal SDK. The task builds Release
archives, preserves target entitlements, and keeps
the resolved version/build unchanged during Xcode export. Archives are not
published as artifacts.
The `.p8` file is created with owner-only permissions outside the checkout and
removed on normal exit, errors, and handled termination signals.

The pinned [Swift CloudKit dependency](https://github.com/VergeGroup/swift-cloud-kit-stack) is public; CI resolves it without a package access token.

## Version and build-number selection

Both dry-run and real deployment start with a read-only ASC plan:

1. Resolve exactly one ASC app by the catalog's main application `bundle_id` using
   `asc apps list --bundle-id ... --paginate --output json`.
2. For each requested platform (`IOS`, `MAC_OS` or `TV_OS`), use
   `asc versions list --app ... --platform ... --paginate --output json`.
   Reuse the single **Prepare for Submission** version when present. Otherwise,
   select the highest numeric version on that platform and increment its last
   component (`1.2.3` → `1.2.4`, `1.9` → `1.10`); use `1.0.0` when no versions
   exist. Version comparison is numeric, not lexical or based on response order.
   Ambiguous preparing versions, API errors, or malformed output stop **all**
   requested platforms before any build/upload.

   An app in the catalog can name its `next_version` (AmbientLight: `3.1`). Without a
   preparing version, it replaces the incremented number until App Store Connect has
   that version or a higher one. ASC refuses to create a version while another one is
   waiting for review, in review, or pending release. An app with a `next_version`
   then uploads its build for TestFlight without creating the version, and a later
   deployment creates it. Apps without a `next_version` stop, as described below.
3. Use `asc builds next-build-number --app ... --platform ... --initial-build-number 1 --output json`.
   This includes processed builds and in-flight uploads across **all versions** on
   that platform, including expired builds. The first build is `1` when none exist;
   a new marketing version does not reset the build number.

On real deployment only, after confirmation (or `--yes`), the task revalidates the
entire plan and creates missing versions with
`asc versions create --app ... --platform ... --version ... --release-type MANUAL --output json`.
It re-reads ASC to verify each created version is preparing and the selected
version/build numbers remain unchanged before starting generation or archiving.
Creation errors stop deployment; they do not fall back to another version. Apple
must allow a new version in the app's current lifecycle state, and the key must
have version-creation permission. Creation does not copy/edit existing store
metadata, submit for review, or publish a release. If a later platform or build
fails, an already-created version is retained and reused on retry.

The selected marketing version and build number are printed, then supplied as
`MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` for the archive and build-settings
queries. This overrides repository development versions without editing xcconfig
files, and applies to embedded extensions too. AmbientLight also uses these build
settings in its Info.plist while keeping its existing local defaults. Actual app
and extension plist values and the app bundle ID are verified before signing.
`manageAppVersionAndBuildNumber` is disabled so Xcode cannot renumber the upload.
The non-secret `version-plan.json` is kept beside local archives.

After all archives finish, the task re-reads ASC before starting any upload and
stops if the selected version, state, or next build number changed. This recheck
never creates a version. This is not an
atomic reservation: external/local uploads can still race after the recheck.
Same-app GitHub runs are serialized; avoid independent simultaneous uploads and
rerun deployment to rebuild with fresh numbers after a conflict.

ASC uses the same team key as Xcode, with keychain access bypassed and saved ASC
profiles/configuration and bearer-token overrides isolated from the invocation.
The key remains only in the restricted temporary directory, including for dry-run.

## Local invocation

Use `mise publish Farg --only asc` to upload Färg to App Store Connect. Actions
uses this command for live uploads of all configured platforms for one app.
Platform-specific retries and authenticated dry runs still use `mise deploy`.
The `mise publish` dry run only lists targets offline.

To upload every catalog app from a Mac, run `mise publish --only asc`. Omit
`--only asc` to also publish the five private Tuist previews. See the
[bulk publish instructions](ADHOC_DISTRIBUTION.md#publish-from-a-mac) for preflight and retries.

Existing 1Password setup remains supported through `.mise.local.toml.example`:

```sh
mise install
mise deploy Verse --dry-run
mise deploy Verse --platform macOS
mise deploy Journal
mise deploy Tinycurve --platform macOS
```

Alternatively, supply all three environment values: `MUAPPS_ASC_KEY_ID`,
`MUAPPS_ASC_ISSUER_ID`, and `MUAPPS_ASC_PRIVATE_KEY`. Do not put credentials in
tracked files or command arguments. An incomplete environment configuration fails
without falling back to 1Password. Non-interactive uploads require `--yes`; dirty
checkouts remain blocked unless `--allow-dirty` is explicitly supplied.
