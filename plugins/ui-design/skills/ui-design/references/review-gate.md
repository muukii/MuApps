# Review gate

Step 8 of the loop, and the whole job when asked to review existing UI. One critical failure
sends the work back. Praise is not a review: every item gets pass or fail with evidence.

## The gate

| # | Item | Passes when | Typical failure |
| --- | --- | --- | --- |
| 1 | One Thing | The subject and the primary action are clear within half a second | Several elements shout equally; the primary action is buried |
| 2 | Hierarchy | At most 3 text sizes in one viewport; important information is in the paragraph, not only in a heading | Five sizes; key facts in a small heading |
| 3 | Progressive disclosure | Layer 0 alone communicates the value; details are one layer away | Everything shown at once, or everything behind tabs |
| 4 | Interruptible | All four interruption tests pass | Input locked until an animation ends; rapid taps break state |
| 5 | Scroll | Scrolling is native, speed unchanged | Smooth-scroll takeover; cannot stop where intended |
| 6 | Tappable | Whole cards respond; carousels work by drag, swipe and trackpad | Opens only from an icon; button-only carousel |
| 7 | Value order | Experience, then save or share, then signup | Signup wall before any experience |
| 8 | Colour and type | Colour maps to content; no decorative motif repeated; sheet limits hold | Near-identical colours adjacent; the same animation reused everywhere |
| 9 | Signature | One signature interaction and one or two showstoppers are named and built | Uniformly "somewhat polished" with nothing memorable |
| 10 | Reduction | Every element can be justified in one sentence | Elements nobody can explain remain |

Also confirm the sheet-level checks from `constraint-sheet.md` (4pt grid, concentric radii, no
double padding, both themes defined, hit targets).

## How to check

- **Measure, do not eyeball**, wherever a number exists. On the web run
  `scripts/check_page.js` (overflow, type sizes per viewport, small hit targets, console
  errors, frame rate) and `scripts/check_interrupt.js` (the four tests). In SwiftUI, count
  distinct font styles on screen and run the four tests by hand with slow animations.
- For item 4 on anything used on phones, test with touch input at phone width as well as with a
  mouse (`check_interrupt.js --touch`). A mouse-only pass is not a pass.
- A pass in your own table is a claim, not evidence. Each pass names how it was measured; an
  item that was not measured is marked "not verified", never "pass".
- Take a screenshot at phone width and at desktop width, in light and dark, and look at them.
  A check script cannot see that two colours are too close.
- For item 1, describe what you see first in the screenshot before reading the code. If your
  first description is not the One Thing, the item fails.
- For item 10, list each element with its one-sentence reason. Anything without one is the
  fix list.

## Report format

```markdown
## Review gate

| # | Item | Result | Evidence |
| --- | --- | --- | --- |
| 1 | One Thing | pass | Headline "…" and the single filled button "…" are the only high-contrast elements above the fold |
| 2 | Hierarchy | fail | 4 sizes in the first viewport: 56, 20, 16, 12 (card title uses 16) |
| … | | | |

### Fixes
- Item 2: **correct**. Card title to the paragraph size with weight 600; remove the 16 step.

### Verified how
- Automated: check_page.js at 390 and 1280; check_interrupt.js on the detail sheet.
- By eye: screenshots, light and dark.
- Not tested: real touch on a device.
```

Each fix is one of three kinds: **remove** it, **correct** it (state the constraint and the
number), or **reorder** it. Say what was not tested; an unverified item is not a pass.

## Presenting

When showing work on slides or a summary screen, keep each to seven lines of text. If it does
not fit, the structure is not finished.
