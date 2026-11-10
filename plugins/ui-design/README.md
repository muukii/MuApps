# ui-design

A skill for designing and building UI with a constraints-first, prototype-first process, for the
web and SwiftUI. Instead of asking a model to "make it look good", it fixes the order of work:

1. **One Thing** — one sentence for what the screen is for, and one primary action.
2. **Layers** — show the One Thing and at most three entry points; details are one tap away.
3. **Constraint sheet** — grid, spacing scale, concentric radii, three type sizes, one accent,
   named motion values. Nothing off the sheet gets used.
4. **State sketch** — boxes and arrows, including what happens on interruption.
5. **Variations** — enumerate every legal layout and show them on one contact sheet. The human
   picks.
6. **Prototype** — interruptible, native scroll, whole targets, one signature interaction.
7. **Dials** — expose every tunable value and the underlying structure; tune by hand; write
   the values back.
8. **Review gate** — ten items, pass or fail with evidence.

It scales down: a spacing fix is restated as a constraint and applied, without the full loop.

## Contents

```
skills/ui-design/
  SKILL.md                    the process and when to use which part
  references/                 one file per step, plus web.md and swiftui.md
  assets/web/ui-kit.js        spring, velocity tracking, variation enumerator, dials panel
  scripts/check_page.js       overflow, text sizes, hit targets, off-grid values, frame rate
  scripts/check_interrupt.js  the four interruption tests
  evals/                      test cases
```

The check scripts need [Playwright](https://playwright.dev).

## Install

This folder is a plugin. The repository root carries marketplace manifests that point at it.

Claude Code:

```bash
claude plugin marketplace add muukii/MuApps
```

```bash
claude plugin install ui-design@muapps
```

Codex:

```bash
codex plugin marketplace add muukii/MuApps
```

To publish it from its own repository later, move `plugins/ui-design/` together with
`.claude-plugin/marketplace.json` and `.agents/plugins/marketplace.json`, and update the
`homepage` and `repository` fields in the three `plugin.json` files.

## Credit

The approach follows Marvin Schwaibold's public account of how he works (structured
randomization, layered disclosure, interruptible interaction, exposing parameters, key widgets
first). The constraint framing and the concentric radius rule are shared with Adam Perlis's
`design-constraints` skill, which draws on the same account. The defaults, checks and pitfalls
come from applying the process.
