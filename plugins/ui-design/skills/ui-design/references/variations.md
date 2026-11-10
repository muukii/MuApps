# Variations: structured randomization and the contact sheet

Step 5 of the loop. The goal is a large set of layouts that are all legal by construction, laid
out so a human can scan and compare them in seconds. The quality of the decision depends on how
many real alternatives were on the table, so three hand-made options is not enough, and one
option per screen cannot be compared at all.

Use this step when the layout is the open question: an exploration, or a deliverable where the
user asked to see options. Skip it for a fix, when the project or the platform already dictates
the layout, and when the user asked for a finished screen: there, choose the standard layout
and deliver it.

**Keep the machinery out of the product.** The variant type, the enumerator, the rules and the
contact sheet belong to the playground or to a separate debug-only file. Once a variant is
picked, the product code contains that one layout, written plainly, with no variant parameter
and no branching left behind.

## Procedure

1. **Name the levers.** A lever is one dimension that may vary, with a short list of legal
   values taken from the constraint sheet. Typical levers: position of the main object
   (left / right / below), its column span, text alignment, headline step, arrangement inside a
   component (stacked / side by side), image share, card variant, background treatment.
2. **Name what is fixed.** The material itself (copy, images, data), the grid, the spacing
   scale, the type scale, the safe space. Variations never touch these. Same material in every
   frame is what makes frames comparable.
3. **Write the rules as checks.** A rule is a predicate that rejects a combination, with a
   one-line reason a human can read. For example: "centred text only when the player sits below
   it", "a 72 headline needs a text column of at least 6", "side-by-side needs a span of 8 or
   more". Rules come from the sheet and from legibility, not from taste.
4. **Enumerate everything.** Generate the full cross product of lever values, run every rule,
   keep the legal ones, and count the rejected ones per rule. Do not sample by intuition; the
   interesting options are often the ones you would not have drawn.
5. **Aim for dozens.** If fewer than about 20 survive, add a lever or loosen a rule that was
   taste in disguise. If hundreds survive, the levers are too fine; merge values.
6. **Shuffle with a fixed seed** so the order carries no ranking and stays stable between runs.
7. **Render one contact sheet.** Every legal variant in one grid, each labelled with its lever
   values and a number. Never present variants one at a time.
8. **The human picks.** Do not rank, star, or recommend. Record the pick and a one or two
   sentence reason. Note what the rejected ones had in common ("every variant where the
   headline competes with the image is weak") and turn that into a new rule for next time.
9. **Only the pick moves on.** Until a pick exists, build with a baseline and label it as
   unranked, so nobody mistakes it for a recommendation.

If the output looks bad across the board, fix the sheet or the rules. Rewording the request
while the rules stay the same produces the same space again.

## How to render the contact sheet

Thumbnails must be cheap enough to show dozens at once and true enough to compare.

- **Schematic frames** (default): each frame is a small box model of the layout, drawn with the
  same grid logic as the real page: a block for the headline with height by type step, lines
  for the paragraph, a pill for the action, a block for media. Proportions are real; detail is
  not. These render instantly and make structure easy to compare.
- **Live frames**: when the difference is in the detail (card styling, colour mapping), render
  the real component scaled down, with real content.
- **One implementation.** Drive the thumbnails and the real layout from the same variant object
  (the same function that computes grid columns), so a frame cannot promise a layout the page
  will not produce. Picking a frame applies that variant to the prototype.
- State the breakpoint the frames show. If the layout collapses on a phone, say which levers
  still matter there.

State the numbers at the top of the sheet: how many combinations, how many legal, how many
rejected per rule. This is evidence that the space was actually covered.

## Web

`assets/web/ui-kit.js` provides `enumerateVariants(levers, rules, seed)`, which returns
`{ legal, rejected, total }` with the legal list already shuffled. Example:

```js
const LEVERS = { player: ['right', 'left', 'below'], span: [6, 7, 8, 12], align: ['left', 'center'], headline: [48, 56, 72] };
const RULES = [
  ['Centred text only when the player sits below it', v => v.align === 'center' && v.player !== 'below'],
  ['A 72 headline needs a text column of at least 6', v => v.player !== 'below' && v.headline === 72 && 12 - v.span < 6],
];
const { legal, rejected, total } = UIKit.enumerateVariants(LEVERS, RULES, 2104);
```

Give the prototype one `applyVariant(v)` function that sets custom properties or data
attributes, and call the same column maths from the thumbnail renderer. Keep the contact sheet
in the debug surface with the dials, not in the product UI, and remember the pick per browser
(`localStorage`, guarded with try/catch).

## SwiftUI

Model the levers as a value type and generate the legal set the same way:

```swift
struct HeroVariant: Hashable {
  var mediaPosition: MediaPosition   // .top, .bottom, .background
  var alignment: HorizontalAlignment
  var titleStyle: TitleStep          // from the type scale only
  var cardStyle: CardStyle
  static var legal: [HeroVariant] { /* cross product, then filter by rules */ }
}
```

Show them together: a debug-only screen with a `LazyVGrid` of scaled-down instances
(`.scaleEffect` inside a fixed frame), each labelled, where tapping one applies it; or a
`#Preview` that lays out the grid for a screenshot. Compare on a device or simulator, not in a
list of separate previews.

## Gate for this step

- Levers, fixed items and rules are written in the design sheet.
- The contact sheet shows every legal variant at once, with counts.
- No variant is marked as preferred by you. The pick, when made, has a recorded reason.
