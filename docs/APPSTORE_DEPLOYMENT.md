# App Store Connect deployment

## GitHub Actions

After the workflow is merged into the default branch, open
[Deploy to App Store Connect](https://github.com/muukii/MuApps/actions/workflows/deploy-appstoreconnect.yml)
and choose **Run workflow**:

1. Choose the branch and one app: Verse, Journal (Tinycurve), AmbientLight, or Färg.
2. Leave **platform** at `all`, or select one configured platform. Only Journal
   currently configures native macOS; `all` deploys both its iOS and macOS builds.
3. Run with **dry-run** checked first. This checks catalog selection and credential
   presence/format, but does not contact Apple, build, or verify signing permissions.
4. Uncheck **dry-run** and run again to archive and upload to App Store Connect.

The workflow does not run on pushes, select every app, submit for App Review, or
publish a public release. Same-app runs queue rather than interrupt an upload.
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
configured. Successful dry-run validation does not establish any of these permissions.

The runner is `macos-26`, with Xcode 26.6 selected explicitly and Tuist/xcbeautify
installed from `mise.toml`. Update the Xcode path alongside runner-image changes.
Submodules are checked out recursively. The task disables Tinycurve's Reveal SDK
for distribution, builds Release archives, preserves target entitlements, and lets
Xcode manage build numbering during upload. Archives are not published as artifacts.
The `.p8` file is created with owner-only permissions outside the checkout and
removed on normal exit, errors, and handled termination signals.

## Local invocation

Existing 1Password setup remains supported through `.mise.local.toml.example`:

```sh
mise deploy Verse --dry-run
mise deploy Journal
mise deploy Tinycurve --platform macOS
```

Alternatively, supply all three environment values: `MUAPPS_ASC_KEY_ID`,
`MUAPPS_ASC_ISSUER_ID`, and `MUAPPS_ASC_PRIVATE_KEY`. Do not put credentials in
tracked files or command arguments. An incomplete environment configuration fails
without falling back to 1Password. Non-interactive uploads require `--yes`; dirty
checkouts remain blocked unless `--allow-dirty` is explicitly supplied.
