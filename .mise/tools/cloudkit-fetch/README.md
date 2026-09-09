# Tinycurve CloudKit fetch

From this repository:

```sh
mise cloudkit-fetch
mise cloudkit-fetch -e production
mise cloudkit-fetch -e production --zone 'Vault-<UUID>' --limit 50
mise cloudkit-fetch -e production --all-pages > .tmp/cloudkit-production.json
mise cloudkit-fetch --help
```

The default is Development, with at most 20 changes per zone. The command uses
this Mac's iCloud account to read Tinycurve's private database through native
CloudKit. It fetches system metadata: record type, ID, creation time, and
modification time. User text and media fields are excluded.

JSON is written to stdout; progress is written to stderr. `moreComing` indicates
that the zone has more pages. `--all-pages` follows them using disposable,
in-memory tokens. The fetch process is stopped after 120 seconds. Unsupported
zones are explicitly skipped, and record/operation failures produce a nonzero
exit status. A bounded sample is not a total record count or sync-convergence
claim.

The command performs no CloudKit writes, changes no subscriptions, starts no
app sync engine, and accesses no local app database. It does not require the
CloudKit Console web session or a `cktool` token.

## Requirements and build cache

- macOS, Python 3.9 or newer, and Xcode.
- An existing signed native Tinycurve Debug or DebugProduction build in Xcode's
  default DerivedData. If missing, run `tuist install` and `tuist generate`,
  then build the Tinycurve scheme for My Mac in Xcode.
- A valid local signing identity authorized by that app's provisioning profile.

The command discovers the app and signing identity automatically. For a custom
build location, pass `--app /path/to/Tinycurve.app`. The profile must authorize
the selected CloudKit environment. No private key or token is copied into the
repository.

The small Foundation/CloudKit executable is compiled and signed on first use,
then cached under `.tmp/cloudkit-fetch/<environment>`. Source, profile,
entitlement, identity, architecture, and compiler changes invalidate the cache.
The existing Tinycurve app is not modified. No Tuist-generated project is used
to compile this standalone tool.

## Scope of verification

A successful fetch establishes native account, zone, and record-read access on
this Mac at that time. Browser authentication and automatic receiving in the
app remain separate checks.
