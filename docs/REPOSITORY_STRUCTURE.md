# MuApps Repository Structure

MuApps separates projects by release intent. Directory placement is part of
the repository contract; it is not only a visual grouping.

```text
Apps/         Release-targeted applications
Experiments/  Active PoCs, labs, scaffolds, and archived experiments
Shared/       Cross-app framework modules
```

## Apps

`Apps/` contains applications intended to participate in release distribution.
An app is not automatically deployed merely because it lives here: App Store
Connect membership remains explicit in `.mise/appstore-apps.json`.

Current release-targeted projects:

- `AmbientLight`
- `BrightroomApp` (product name: Brightroom)
- `Farg`
- `Journal` (product and scheme name: Tinycurve)
- `Verse`
- `VoiceRecorder`

### App-local targets

Projects with multiple app-owned targets use SPM-style target roots. Production
sources live under `Sources/<TargetName>`, and test sources live under
`Tests/<TestTargetName>`. For example, Farg keeps its application sources in
`Sources/Farg`, its local modules in `Sources/FargStabilization`,
`Sources/FargMotionBlur` and `Sources/ToneCurveUI`, and their tests in matching
target-named folders under `Tests/`. BrightroomApp keeps its application
sources in `Sources/BrightroomApp`, its editor module in `Sources/PhotoEditor`,
and the editor's tests in `Tests/PhotoEditorTests`.

Resources that one target owns, such as its String Catalog, live under
`Resources/<TargetName>`, as in BrightroomApp and Journal. Project-level
resources and configuration that are not owned by one Swift target—such as
icons, metadata, tools, and xcconfig files—remain at the project root.

## Experiments

`Experiments/` contains executable projects used for proofs of concept, API or
interaction labs, product prototypes, and scaffolding. Active experiments stay
in the root Tuist workspace so the local `mise test` gate keeps them buildable,
but they do not belong in release distribution configuration.

Current active experiments:

- `CodexPet`
- `ColorPlayground`
- `HearAugment`
- `HelloWorld`
- `SafariReactor`
- `TabLab`

Archived experiments remain directly under `Experiments/`. Record their
lifecycle as `Archived` in Linear and remove them from `Workspace.swift`.
Keeping the directory flat preserves the same `../../Shared` dependency depth
for active and archived projects.

## Shared

`Shared/` contains modules with a stable cross-app contract. Code does not move
here merely because two projects look similar; the concepts must be expected to
evolve together. App-specific and experiment-specific modules stay with their
owning project.

## Lifecycle changes

Promoting an experiment to a release-targeted app requires one atomic change:

1. Confirm the lifecycle decision and record it on the Linear issue.
2. Move `Experiments/<Project>` to `Apps/<Project>` with Git history preserved.
3. Move the project from the experiment section of `Workspace.swift` to the
   release section.
4. Add only the distribution configuration that has actually been approved.
5. Update path-bearing documentation and record the new lifecycle and
   repository path in Linear as described in
   [Project Management](../PROJECT_MANAGEMENT.md#linear-workspace).
6. Generate the Tuist workspace and verify the project in its release lane.

Archiving reverses only the active-registration parts: keep the source under
`Experiments/`, record the lifecycle as `Archived` in Linear, and remove the
project from the workspace. Do not delete or restore archived source solely to
make the directory inventory look complete.
