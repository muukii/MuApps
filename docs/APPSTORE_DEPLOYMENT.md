# App Store Connect deployment

## GitHub Actions

### Automatic uploads from main

[Deploy changed apps](https://github.com/muukii/MuApps/actions/workflows/deploy-changed-apps.yml)
runs on each push to `main`, including merged pull requests. It compares the
entire push's before/after revisions locally, including deletions and both sides
of renames; GitHub's changed-path filter limit does not truncate the selection.
Only apps in `.mise/appstore-apps.json` are eligible:

- App-local code, resources, entitlements, and project/version settings select
  that app. `Tests/`, `UITests/`, `docs/`, and root agent/README files do not.
- Each app's `dependency_paths` lists the shared module and local-package paths
  that also select it. A submodule pointer change selects its listed consumers.
  Keep these paths synchronized when adding or changing dependencies. This is
  an explicit deployment policy, not a Swift/Tuist manifest parser.
- `Shared/Project.swift` selects apps with a `Shared/` dependency. `Tuist/`,
  `Tuist.swift`, `Workspace.swift`, and `mise.toml` conservatively select every
  catalog app because they configure the shared build/toolchain. Markdown
  documentation in shared/Tuist paths does not select their consumers.
- Experiments, non-catalog apps, repository documentation, deployment tooling,
  workflow configuration, and catalog-only edits do not initiate uploads. Use
  the manual workflow to bootstrap a catalog entry or retry a tooling fix.

An empty selection stops without installing deployment tools or contacting
Apple. Otherwise, deployment tooling verification must pass before a matrix
calls the same `Deploy to App Store Connect` workflow with `dry-run: false` and
`platform: all`. One app's failure does not cancel other apps. This checks
deployment tooling, not application unit tests or end-to-end behavior.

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
uploads builds to App Store Connect for TestFlight processing; it does not
submit for App Review, publish publicly, or automatically assign external
TestFlight groups. Apple processing and any required beta review remain separate.

### Manual validation and retries

Open
[Deploy to App Store Connect](https://github.com/muukii/MuApps/actions/workflows/deploy-appstoreconnect.yml)
and choose **Run workflow**:

1. Choose the branch and one app: Verse, Journal (Tinycurve), AmbientLight, or Färg.
2. Leave **platform** at `all`, or select one configured platform. Only Journal
   currently configures native macOS; `all` deploys both its iOS and macOS builds.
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

The runner is `macos-26`, with Xcode 26.6 selected explicitly and Tuist/xcbeautify
and [ASC CLI](https://github.com/rorkai/App-Store-Connect-CLI) 6.5.3 installed from
`mise.toml`. Update the Xcode path alongside runner-image changes.
Submodules are checked out recursively. The task disables Tinycurve's Reveal SDK
for distribution, builds Release archives, preserves target entitlements, and keeps
the resolved version/build unchanged during Xcode export. Archives are not
published as artifacts.
The `.p8` file is created with owner-only permissions outside the checkout and
removed on normal exit, errors, and handled termination signals.

### Private Swift package access

Non-dry-run deployments also need the repository Secret
`SWIFT_PACKAGE_READ_TOKEN` to resolve
[`VergeGroup/swift-cloud-kit-stack`](https://github.com/VergeGroup/swift-cloud-kit-stack).
The checkout's `GITHUB_TOKEN` cannot read a different private repository.

1. Create a [fine-grained personal access token](https://github.com/settings/personal-access-tokens/new)
   with **VergeGroup** as the resource owner, select only
   **swift-cloud-kit-stack**, and grant **Contents: Read-only**. Obtain any
   organization approval required before using the token, and set an expiration.
2. In [MuApps Actions Secrets](https://github.com/muukii/MuApps/settings/secrets/actions),
   choose **New repository secret**, name it `SWIFT_PACKAGE_READ_TOKEN`, and paste
   the token. Renew this Secret before the token expires.

The workflow fails before invoking `mise deploy` if this token is missing.
It masks the encoded credential and passes it through process-local Git settings
scoped to the dependency URL. It does not persist credentials in Git config,
manifests, or artifacts. A dry run does not fetch dependencies and does not require
the token; it therefore does not verify private-package access.

Local builds use the developer's existing Git credential helper with access to
the private repository; no new local deployment variable is required. Confirm
access with `git ls-remote https://github.com/VergeGroup/swift-cloud-kit-stack`,
then run `mise exec -- tuist install`. Never put a token in the package URL.

## Version and build-number selection

Both dry-run and real deployment start with a read-only ASC plan:

1. Resolve exactly one ASC app by the catalog's main application `bundle_id` using
   `asc apps list --bundle-id ... --paginate --output json`.
2. For each requested platform (`IOS` or `MAC_OS`), use
   `asc versions list --app ... --platform ... --paginate --output json`.
   Reuse the single **Prepare for Submission** version when present. Otherwise,
   select the highest numeric version on that platform and increment its last
   component (`1.2.3` → `1.2.4`, `1.9` → `1.10`); use `1.0.0` when no versions
   exist. Version comparison is numeric, not lexical or based on response order.
   Ambiguous preparing versions, API errors, or malformed output stop **all**
   requested platforms before any build/upload.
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

Existing 1Password setup remains supported through `.mise.local.toml.example`:

```sh
mise install
mise deploy Verse --dry-run
mise deploy Journal
mise deploy Tinycurve --platform macOS
```

Alternatively, supply all three environment values: `MUAPPS_ASC_KEY_ID`,
`MUAPPS_ASC_ISSUER_ID`, and `MUAPPS_ASC_PRIVATE_KEY`. Do not put credentials in
tracked files or command arguments. An incomplete environment configuration fails
without falling back to 1Password. Non-interactive uploads require `--yes`; dirty
checkouts remain blocked unless `--allow-dirty` is explicitly supplied.
