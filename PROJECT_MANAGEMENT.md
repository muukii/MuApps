# MuApps Project Management Contract

This document is the shared project-management instruction for agents working
in this repository. `AGENTS.md` and `CLAUDE.md` are entry points; keep the
detailed workflow here so Codex and Claude follow the same contract.

## Linear workspace

Use the `Mu` team (`MU`) in the [MuApps Linear workspace](https://linear.app/muapps).

- **Issues** track work, scope, priority, acceptance criteria, progress,
  dependencies, and verification. Use the existing project when one applies
  and file the issue directly in the team otherwise.
- **Documents** hold product and technical specifications, as well as
  decisions that apply across issues. Attach them to the relevant project or
  issue, or to the team for shared guidance. Link them from related issues.
- **Project overviews** record the app or experiment's lifecycle and current
  repository path. If there is no project for the app or experiment, record
  these in a Linear document for that app or experiment and link it from
  lifecycle issues.

## Source contract

The sources have distinct responsibilities:

- Linear records product intent, scope, priority, lifecycle, acceptance
  criteria, decisions, and progress.
- Git specifications record the current implementation contract beside the
  code so behavior and documentation can be reviewed in the same diff.
- Code and tests provide the implemented behavior and verification evidence.

For a user-facing functional change, update the related Linear specification
document and the relevant Git specification in the same work item. Follow
the documentation policy in `AGENTS.md` and any applicable App instructions.

A bug fix that only restores already documented behavior does not require a
specification rewrite when the documentation remains correct. An internal
refactor normally does not change a product specification. Update the Linear
technical specification or decision when a refactor changes a public contract,
architecture boundary, persistence/sync ownership, or data model.

If code and a specification disagree, record the discrepancy in the Linear
issue and mark the affected specification text as provisional until intent is
confirmed.

## What requires an issue

Create or reuse a Linear issue for material work:

- user-facing features or behavior changes;
- bug fixes that require code changes;
- architecture, persistence, sync, data-model, or integration work;
- research whose result will drive a later decision;
- migrations, releases, operations, or durable documentation work.

Usually do not create an issue for:

- a short answer that completes the request;
- read-only inspection with no requested follow-up;
- typo or formatting changes that do not alter meaning;
- a small disposable local experiment.

For answer-only or diagnosis-only requests, do not update Linear unless the
user requested durable tracking or the repository instruction explicitly
requires it. For implementation requests, issue creation and status updates are
part of the authorized project workflow.

## Start-of-work workflow

1. Read `AGENTS.md`, `CLAUDE.md`, this document, the applicable App-level
   instructions, and the relevant Git specification.
2. Confirm the current branch, worktree, dirty diff, and actual code path.
   Preserve unrelated user changes.
3. Search Linear for existing projects, issues, specifications, and
   decisions. Reuse records that cover the same work.
4. Associate the issue with an existing project when applicable. Link the
   specification document whenever the work implements or changes one.
5. Before implementation, record:
   - objective;
   - in-scope and out-of-scope behavior;
   - testable acceptance criteria;
   - verification plan;
   - dependencies, assumptions, and unresolved questions.
6. Set `In Progress` only when work actually starts.

Do not infer product lifecycle, owner, priority, or approval from directory
existence, recent commits, or an apparently complete implementation. Leave
unknown fields unset and record open questions on the issue.

## Issue sizing and status

Prefer a single independently verifiable deliverable that takes one to two
days. Split work estimated at more than three to four days before moving it to
`Todo`.

- `Backlog`: work needs scoping or is not ready to start.
- `Todo`: dependencies and completion conditions are clear.
- `In Progress`: work is actively happening.
- `In Review`: implementation is complete from the implementer's perspective
  and awaits code review, QA, or user review.
- `Done`: acceptance criteria, required review, verification, and
  specification synchronization are complete.
- `Canceled`: intentionally stopped. Record why.

When work is blocked, link any blocking issues and record the cause, impact,
and condition for resuming on the issue.

## During implementation

- Add progress notes after meaningful milestones, scope changes, or blockers;
  do not stream low-value activity logs.
- Record product, UX, architecture, or process decisions with durable
  consequences on the issue. Use a linked Linear document when the decision
  applies across issues. Include context, options, rationale, trade-offs,
  consequences, and when to revisit the decision.
- Add the pull-request URL to the issue when one exists.

## Completion workflow

Before reporting completion:

1. Check every acceptance criterion.
2. Record the exact build, test, Simulator, device, or manual review evidence.
   Also state what was not exercised.
3. Re-evaluate whether both the Linear specification and Git specification
   require updates.
4. Record the result, limitations, remaining work, verification, and PR URL on
   the issue.
5. Set the final status based on verification and any required review.

## Linear access and failure handling

- Use the configured Linear integration. When Linear is unavailable, continue
  repository work that can proceed independently, record pending updates in
  `.tmp/implementation-notes.md`, and report them in the handoff.
- Preserve existing records. If a write times out, check whether it succeeded
  before retrying.
