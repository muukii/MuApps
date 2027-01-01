# MuApps Repository Structure

MuApps separates projects by release intent, and release-targeted apps by app name and then platform. Directory placement is part of
the repository contract; it is not only a visual grouping.

```text
Apps/<App>/ios/      Release-targeted Apple platform applications (iOS, macOS and tvOS)
Apps/<App>/android/  Release-targeted Android applications
Apps/<App>/web/      Release-targeted web applications
Experiments/         Active PoCs, labs, scaffolds, and archived experiments
Shared/              Cross-app Swift framework modules
```

## Apps

`Apps/<App>/<platform>/` contains applications intended to participate in release distribution.
An app is not automatically deployed merely because it lives here: App Store
Connect membership remains explicit in `.mise/appstore-apps.json`.

Each app shares one parent directory across platforms. `Apps/<App>/android/` is created with
the first Android app. The Tuist workspace, `Shared/`, and `Packages/` serve `Apps/<App>/ios/`
and `Experiments/`.

Current release-targeted projects in `Apps/<App>/ios/`:

- `AmbientLight` (product name: Dusklit; its Apple TV version is not distributed yet)
- `BrightroomApp` (product name: Brightroom)
- `Farg`
- `Fil`
- `Journal` (product and scheme name: Tinycurve)
- `Mood`
- `Verse`
- `VoiceRecorder`

Current release-targeted projects in `Apps/<App>/web/`:

- `AmbientLight` (product name: Dusklit)
- `Verse` (a deployed trial; whether it will be released is not decided)

### App-local targets

Projects with multiple app-owned targets use SPM-style target roots. Production
sources live under `Sources/<TargetName>`, and test sources live under
`Tests/<TestTargetName>`. For example, Farg keeps its application sources in
`Sources/Farg` and its Tone Curve controls in `Sources/ToneCurveUI`.

Farg also owns the `FargCamera` capture screen and the `FargMedia` rendering
framework under `Apps/Farg/ios/Sources/`. Mood links `FargCamera` from that
project and supplies its own read-only Looks from `Apps/Mood/ios/Resources/Looks/`.

A web version of an app lives in `Apps/<App>/web`. It belongs to no Swift target, and
changes there do not start an iOS deployment.

Project-level resources and configuration that are not owned by one Swift
target—such as icons, metadata, tools, and xcconfig files—remain at the project
root.

## Experiments

`Experiments/` contains executable projects used for proofs of concept, API or
interaction labs, product prototypes, and scaffolding. Active experiments stay
in the root Tuist workspace so the local `mise test` gate keeps them buildable,
but they do not belong in release distribution configuration.

Current active experiments:

- `AudioTimelinePlayground`
- `ChatGPTPlanDemo`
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
2. Move `Experiments/<Project>` to `Apps/<Project>/ios` with Git history preserved, and
   change `../../Shared` to `../../../Shared` in its `Project.swift`.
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
