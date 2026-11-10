---
name: ui-design
description: >-
  Design and build UI through a constraints-first, prototype-first process: fix
  the One Thing, structure content in layers, write a constraint sheet, sketch
  states, generate many legal layout variations for the human to choose from,
  build an interruptible prototype, expose tuning dials, then pass a review
  gate. Use this skill whenever the user asks to design, build, restyle,
  polish or review any user interface on the web or in SwiftUI: a screen, a
  landing page, a component, a card, sheet or carousel, an animation, gesture
  or transition, design tokens, a layout exploration, or when they say a UI
  "feels off", "looks generic" or "needs polish" (UIを作って, 画面を作りたい,
  デザインを直して, アニメーションを気持ちよくして). Use it even when the
  request does not mention design process, because unconstrained UI generation
  is exactly what it replaces.
---

# UI design: constraints first, prototype first

A model asked to "make a nice UI" guesses. It guesses spacing, radius, type sizes, colour and
timing separately for every element, so the result looks plausible and generic, and each
revision guesses again. This skill replaces guessing with a fixed order of work:

1. decide what the screen is for,
2. write the rules of the space down before drawing,
3. explore only inside those rules, in volume,
4. let the human choose,
5. build something that can be touched, and tune it by hand.

Two roles hold throughout. **You generate and implement. The human decides.** Output volume is
never the bottleneck; judgment is. So produce many options and lay them side by side, but do not
rank them, and do not present quantity as quality.

## Size the work before starting

Running the whole process for a padding fix wastes the user's time. Pick the smallest path that
fits the request:

| Request | Path |
| --- | --- |
| A fix or tweak ("the gap is too big", "this animation feels slow") | Restate it as a constraint with a number, change the value on the sheet (create a minimal sheet if none exists), verify the review-gate items the change touches. |
| One component or one interaction | Steps 3, 4, 6, 7 and the relevant gate items. Skip variations unless the layout is in question. |
| A screen, page or flow | All eight steps. |
| A review of existing UI | Step 8 only, then propose fixes as constraints. |

If the project already has tokens, a theme file or a design system, those are the constraint
sheet. Read them first and extend them; never run a second system beside them.

## Working with the human

Three decisions belong to the human: the One Thing, which variation to build, and the final
"feel" values. Ask when asking is cheap and someone is there to answer. Put the proposal in the
question (a drafted One Thing sentence, a recommended option) so one reply settles it.

When nobody can answer (a background run, or the user said to just build it), do not stall and do
not silently decide either. Write the decision down as an **assumption**, keep the alternatives
reachable (an unranked baseline plus the contact sheet, default dial values plus the dials), and
say in the final report which choices are still open.

## The loop

Each step produces something concrete. Keep the written parts in **one design sheet file** next
to the prototype (default `DESIGN_SHEET.md`; use the project's own spec location if it has one)
so the human reads one document, not seven.

### 1. One Thing

Write one sentence: "What the user takes away from this screen is ___." Name the **single
primary action**. Every element must serve that sentence or become a candidate for removal. Two
buttons of equal visual strength in one viewport means the hierarchy has not been decided yet.
For an app screen (not marketing), the One Thing is the job the screen does.
→ `references/structure.md`

### 2. Structure in layers

Inventory the content, weight it, and disclose it one layer at a time: layer 0 shows only the
One Thing and at most three entry points; details live one tap away. Order by importance, top to
bottom, because attention falls off with scroll depth. Nothing critical goes behind a tab,
because most people never open the second tab. Let people use the thing before asking them to
sign up.
→ `references/structure.md`

### 3. Constraint sheet

Before any layout, fix the legal space: column grid, 4pt pixel grid, spacing scale, radius steps
(nested radii are concentric: inner = outer − inset), type scale (at most three sizes in one
viewport, two families, three weights), palette (one accent, mapped to the content), hit-target
minimum, and named motion parameters. From here on, **a value that is not on the sheet does not
get used.** If a new value is needed, add it to the sheet with a reason first. This is what makes
later feedback cheap: a change is an edit to one number, not a new round of guessing.
→ `references/constraint-sheet.md` (template and defaults)

### 4. Sketch the states

Motion is specified by a state sketch, not by adjectives. For each main interaction draw plain
coloured boxes and arrows: start state, end state, what the element does while a finger drags
it, where it lands on release, and **what happens when the user interrupts mid-animation**. If
the interruption arrows cannot be drawn, the interaction is not understood well enough to build.
→ `references/motion.md`

### 5. Variations inside the legal space

When the layout is open, do not design three options by hand. Name the **levers** (what may
vary: position, span, alignment, type step, arrangement, background treatment) and what is
**fixed** (the material, the grid, the type scale). Write the legality **rules** as checks,
enumerate every combination, discard the illegal ones with their reasons, and show every legal
one on a single **contact sheet** grid: dozens, not three. The human scans, compares and picks;
record the reason for the pick. Until they pick, the build uses a baseline that is labelled as
unranked.
→ `references/variations.md`

### 6. Build the prototype

Build in a playground, apart from production code, with real content. Build **component by
component**, starting with the one or two pieces that carry the screen (the showstopper): they
set the standard, and the rest becomes easy and quiet. Non-negotiable behaviour:

- **Interruptible.** Every animation accepts input mid-flight and continues from the current
  position and velocity. No input is ever locked while something animates. A dragged element
  follows the pointer exactly and hands its release velocity to the animation.
- **Native scroll.** No scroll-jacking, smooth-scroll libraries or altered scroll speed.
- **Whole targets.** The entire card is tappable. Carousels move by drag, swipe, trackpad and
  keys, not buttons alone. Sheets close by more than one natural route.
- **One signature.** Name one small interaction that gets disproportionate care (an organic,
  staggered, damped landing) and keep every other motion quiet around it.

→ `references/motion.md`, then `references/web.md` or `references/swiftui.md`

### 7. Expose dials and structure

Do not tune by chat. Put every tunable value (springs, resistance, thresholds, blur, gaps) on a
debug panel, and add toggles that show the underlying structure (grid overlay, hit areas, a live
state readout, slow motion). The human finds values by touch that they could not describe in
words, and hidden implementation mistakes become visible instead of being argued about. When the
values settle, **write them back to the constraint sheet**; the panel is a tool, not the spec.
→ `references/dials.md`

### 8. Review gate

Check the result against the ten-item gate and report pass or fail per item with evidence (the
element, the measured number). Run the bundled checks where they apply. A failed item is fixed
by removing, correcting or reordering, and "everything is evenly somewhat polished" is itself a
failure of item 9.
→ `references/review-gate.md`

## Feedback is a constraint, not a feeling

When the user (or you) says "cleaner", "it feels off" or "more polish", find the number behind
it before changing anything: which spacing step, which radius, which type size, which damping.
"Inner radius should be 16 because the outer is 24 with an 8 inset" can be applied once and
stays applied. "Make it cleaner" produces a different guess every time. If the result is still
wrong after two attempts, stop adjusting the wording of the request and follow the stuck
protocol in `references/dials.md` (look at the structure, look for the missing dimension, split
the task, get a second diagnosis).

## What to hand back

- The prototype, runnable or viewable.
- The design sheet: One Thing and primary action, layer structure, constraint sheet, state
  sketch, variation levers and rules with the pick (or "open") and its reason, final dial
  values, review-gate result.
- A short report: what was built, which decisions are still the human's, which gate items were
  verified and how, and what was not tested.

## Reference files

Read only what the current step needs.

| File | Read when |
| --- | --- |
| `references/structure.md` | Steps 1 and 2: One Thing, layers, top three, anti-patterns |
| `references/constraint-sheet.md` | Step 3: the template, default values, concentric radii, colour and type limits |
| `references/variations.md` | Step 5: levers, rules, enumeration, contact sheet |
| `references/motion.md` | Steps 4 and 6: interruptibility, springs, sheets, carousels, scroll, the four tests |
| `references/dials.md` | Step 7, and whenever you are stuck |
| `references/review-gate.md` | Step 8: the gate table and report format |
| `references/web.md` | Building on the web: patterns, pitfalls, bundled kit and check scripts |
| `references/swiftui.md` | Building in SwiftUI: patterns, pitfalls, debug dials |

Bundled code for the web: `assets/web/ui-kit.js` (spring, velocity tracking, variation
enumerator, dials panel) and `scripts/check_page.js`, `scripts/check_interrupt.js` (Playwright
checks for overflow, type sizes, hit targets, frame rate and interruption). Use them instead of
rewriting them.

## Credit

The approach follows Marvin Schwaibold's public account of how he works: structured
randomization inside strict rules, layered disclosure, interruptible interaction, exposing
parameters instead of prompting, and designing key widgets first to set the standard. The
"state feedback as a constraint" and "component by component" framing and the concentric radius
rule are shared with Adam Perlis's `design-constraints` skill, which draws on the same account.
The specific defaults, checks and pitfalls here come from applying the process.
