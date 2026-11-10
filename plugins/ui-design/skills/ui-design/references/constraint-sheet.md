# The constraint sheet

Step 3 of the loop. The sheet defines the legal space. Variations explore inside it, the build
uses only its values, and feedback edits it. Write it before generating or implementing
anything, and keep it to one page: if it sprawls, it has not been decided yet.

**Existing systems win.** If the project has tokens, a theme, or a design system (CSS custom
properties, a Tailwind config, a Swift `Colors`/`Typography`/spacing file), that is the sheet.
Record what exists, fill only the gaps, and flag conflicts to the human; do not introduce a
parallel scale.

## Template

Copy this into the design sheet and replace the defaults deliberately. Mark where each value
came from: *project* (already in the codebase), *chosen* (decided for this work, with a reason),
or *default* (taken from this template unchanged).

```markdown
## Constraint sheet

### Layout
| Item | Rule |
| --- | --- |
| Column grid | 12 columns on wide screens, 4 on phones; gap 24 / 16; elements snap to column edges |
| Pixel grid | Every size is a multiple of 4. An odd value (13px) is a bug |
| Spacing scale | 4 / 8 / 12 / 16 / 24 / 32 / 48 / 64 / 96, nothing else |
| Section spacing | One step clearly larger than in-section spacing (96 to 160) so each chapter owns its space |
| Side gutter | One value per breakpoint, identical on every screen |
| Radius steps | 0 / 8 / 12 / 16 / 24 / full, nothing else |
| Nested radius | inner = outer − inset (24 outer with a 8 inset gives 16 inner) |
| Hit target | 44 minimum for touch (40 for dense pointer UI) |
| Safe space | One minimum clear space around the logo and headline, constant everywhere |

### Type
| Role | Family | Size / line | Weight |
| --- | --- | --- | --- |
| Headline | (display or serif) | … | … |
| Paragraph | (sans) | … | … |
| Caption | (sans) | … | … |
Limits: at most 3 sizes in one viewport, 2 families, 3 weights.

### Colour
| Token | Light | Dark | Use |
| --- | --- | --- | --- |
| background / surface / surface-2 | … | … | … |
| text / muted / rule | … | … | … |
| accent | … | … | The one most important thing in a view |
Semantic colours (success, warning, danger) are separate and do not count as the accent.

### Motion (named, all exposed on the dials panel)
| Name | Value | Used for |
| --- | --- | --- |
| spring.sheet | stiffness 260, damping 26 | sheets and large transitions |
| spring.snap | stiffness 180, damping 24 | carousels, snapping |
| spring.signature | … | the signature interaction only |
| drag.resistance | 0.35 | rubber band beyond an edge |
| dismiss.threshold | 0.7 | progress below which a sheet closes on release |
```

## Why each limit exists

**4pt grid, closed spacing scale.** When every gap is drawn from nine values, siblings align by
construction and "a bit more space" has exactly one meaning: the next step up. Inventing 20 or
28 for one spot is how a layout drifts.

**Concentric radii.** When a rounded box sits inside another with an inset, the inner corner
must use `outer − inset`, or the gap between the two curves is visibly uneven. With 24 outside
and an 8 inset, the inner radius is 16. With a 12 inset it is 12. If the result goes below 0,
the inner element is square. This one rule removes most "the corners look wrong" feedback.

**No double padding.** A padded container holding padded children pushes content off the edge
its siblings share. Decide which level owns the padding.

**Three type sizes per viewport.** Headline, paragraph, caption. A fourth size is usually a
symptom of unresolved structure (go back to step 2), not a typographic need. Create emphasis
with weight, colour and space before size. Two families at most: one for text, one for
character (serif or display for headlines and art direction only; body text is sans). Use a
monospaced face only for text read by position: timecodes, numeric columns, key hints, IDs.
Define one line height and tracking per size and reuse them everywhere.

**One accent, mapped to content.** The accent marks the single most important thing in a view.
If the product has imagery or data, take the accent from it (the blue of the sky in the photo
becomes that card's accent) so colour carries meaning. Avoid placing two near-identical colours
side by side; they read as an error. Tint the neutrals slightly toward the accent so greys look
chosen.

**One motif, used once or twice.** A gradient animation that appears in the hero, the cards and
the footer stops being special at its second use. Treat a decorative motif as a signature.

**Ambient background recipe.** For a hero with media: duplicate the foreground media, blur it
heavily, and lay it behind. The background's colour and rhythm then follow the content. A
static gradient does not. (Cost note for the web: see `web.md` before blurring a large layer
every frame.)

**Named motion values.** Two or three springs for the whole project, each with a name. A motion
value with a name can be put on a dial and discussed; `0.3s ease` scattered through the code
cannot.

**Themes and platform conditions belong on the sheet.** Light and dark values for every colour
token, safe areas, and (on iOS) Dynamic Type are constraints from the start, not later fixes.

## Using the sheet

- Implement the sheet as tokens first (CSS custom properties on `:root`, or Swift constants),
  then write components only in terms of tokens.
- Before using a value that is not on the sheet, add it with a reason. If you catch yourself
  typing a raw number in a component, stop and check the sheet.
- After tuning with dials, write the final values back here. The sheet is the record.

## Failure modes to check

- A size that is not a multiple of 4, or a gap not on the scale.
- An inner radius equal to the outer radius (should be smaller by the inset).
- Padding applied at two nesting levels.
- More than three text sizes visible at once; a heading that only repeats the paragraph.
- Accent colour used for several unrelated things in one view.
- A colour token defined for one theme only, so the other theme shows the wrong contrast.
- A token referenced in a component but never defined, silently falling back to a default.
- Touch targets under 44.

## Gate for this step

- The sheet fits on one page.
- Every later value comes from the sheet, or the sheet was updated first.
