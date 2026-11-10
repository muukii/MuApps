# Building on the web

Patterns and pitfalls for step 6 and 7 in a browser. Everything here was learned by building
and measuring, so prefer it over instinct.

## Bundled code

- `assets/web/ui-kit.js` — `Spring`, `VelocityTracker`, `rubberBand`, `frameLoop`,
  `enumerateVariants`, `createDials`. Load it with a script tag, or paste it inline when the
  deliverable must be a single file. Read the header comment for usage.
- `scripts/check_page.js <url-or-file>` — overflow, text sizes per viewport, small hit
  targets, values off the 4pt grid, values off the spacing scale (`--scale 4,8,12,…`), nested
  radii that are not concentric, console errors, frame rate, optional screenshots (`--out dir`).
- `scripts/check_interrupt.js <url-or-file> --open <css> --target <css> …` — the four
  interruption tests. Pass `--other` and `--drag` to enable all four, and `--touch` to repeat
  them with touch input at phone size.

Both scripts need Playwright (`require('playwright')`). If it is missing, do the checks by
hand and say so in the report. Mark every debug surface (dials, readouts, contact sheet) with
`data-debug` so the checks ignore it.

## Tokens first

Put the constraint sheet in `:root` as custom properties: spacing steps, radius steps, the three
type sizes with their line heights, colour tokens, and named motion values. Define every colour
token on bare `:root` first, then override in the dark block, so no colour exists in one theme
only. Components reference tokens and never raw numbers. Switch type sizes per breakpoint by
redefining the token, not by adding a fourth size.

A variant or a script that sets a custom property inline on the root beats any media query that
sets the same property. If a value must differ by breakpoint, set separate properties from
script (`--h-size-wide`, `--h-size-phone`) and let CSS choose between them.

## One loop, spring state

Run one `requestAnimationFrame` loop for the page. Keep each animated quantity as a `Spring`.
Event handlers only change targets or, during a drag, set the position; the loop steps the
springs and writes styles.

```js
const sheet = new UIKit.Spring(0);            // 0 closed, 1 open
card.addEventListener('click', () => { sheet.t = 1; });
closeButton.addEventListener('click', () => { sheet.t = 0; });
UIKit.frameLoop(dt => {
  if (!dragging) sheet.step(dt, dials.values.sheetK, dials.values.sheetC);
  render(sheet.x);
}, { slow: () => dials.toggles.slow });
```

CSS transitions do reverse from their current value, so they are acceptable for small one-property
feedback (hover lift, press scale). They carry no velocity and cannot follow a finger, so do not
use them, or keyframe animations, for anything draggable or anything that can be retargeted
mid-flight. Never gate input on `transitionend` or `animationend`.

## Dragging

- Use pointer events. Call `setPointerCapture` once the drag is recognised so moves keep
  arriving outside the element.
- Recognise the drag after a small slop (6 to 8px), lock the axis then, and **re-base the
  origin at that moment** so the element does not jump by the slop distance.
- While dragging, write the position directly from the pointer and zero the spring's velocity.
  On release, set the velocity from a `VelocityTracker` and set the target.
- Decide the release target from position and velocity together (a fast flick dismisses even
  from high up). Put the thresholds on the dials.
- Handle `pointercancel` the same as release with zero velocity; the browser sends it when it
  takes the gesture for scrolling.
- Ignore pointer-down on controls inside the draggable (`e.target.closest('button,input,a')`)
  so buttons still click.

`touch-action` decides who gets the gesture:

| Element | Value | Effect |
| --- | --- | --- |
| Horizontal carousel in a vertical page | `pan-y` | Page scroll stays native; horizontal drags reach your code |
| A sheet you drag in both axes | `none` | Your code gets everything, so its content must fit without touch scrolling |
| A scrubber or slider | `none` | No accidental page scroll while scrubbing |

## Wheel and trackpad

For a horizontal carousel, listen for `wheel` with `{ passive: false }` and call
`preventDefault()` **only when `|deltaX| > |deltaY|`**. Vertical wheel events must pass through
untouched so page scrolling stays native. Apply the delta directly, then snap after about
140ms without wheel events.

## Sheets that grow from a card

- Compute the card's rect and the final rect each frame and interpolate by the spring value.
  Reading the card's rect every frame keeps the animation correct while the page behind is
  scaled or scrolled.
- Scale the sheet's inner content by `currentWidth / finalWidth` from the top-left corner so it
  zooms as one piece; cross-fade a clone of the card face over the first third.
- Hide the origin card (`visibility: hidden`) while the sheet is visible. It still has a rect.
- Recede the page with `transform: scale()` on a wrapper, and set `transform-origin` to the
  centre of the current viewport in page coordinates, or the page will slide as it shrinks.
  A transformed wrapper becomes the containing block for `position: fixed` children, so keep
  the sheet, the backdrop and debug tools outside it.
- When the origin card changes mid-flight, keep the on-screen rect continuous: solve for the
  start rect that reproduces the current rect at the current progress, store its difference
  from the new card's rect as an offset, and ease the offset to zero with zero initial
  velocity (a smoothstep over about 0.45s). An exponential decay starts at full speed and
  reads as a jump.
- Modal state: set `inert` on the page wrapper and lock scrolling only while the target is
  open. Release both the moment closing starts, so the page takes input during the close.
  Use `scrollbar-gutter: stable` on the root so locking scroll does not shift the layout.
- A tap on the sheet itself while it is closing should reopen it: the card under it is hidden
  and cannot be tapped. Handle that on the sheet container with pointer events, not with
  `click` handlers on its controls.
- **The moment the target becomes "closed", make the sheet's content non-interactive**
  (`pointer-events: none` or `inert` on the inner wrapper). Otherwise the fading controls stay
  tappable on top of the shrinking sheet: a tap meant to reopen moves a slider or starts a
  timer instead, and with touch a tap on a range input fires no `click` at all, so the reopen
  is lost and rapid taps end in the wrong state.
- Move focus into the sheet on open and back to the card on close. Escape closes.

## Performance

- Animate `transform` and `opacity`. Changing width and height per frame is acceptable for one
  element with fixed-size children; avoid it for lists.
- **Do not put a CSS `filter: blur()` on a large layer whose content changes every frame.** It
  re-rasterises the whole layer each frame; a full-width blurred video background dropped a
  test page from 61 to 9 frames per second. For an ambient background, copy the media into a
  canvas only a few pixels wide and let the browser scale it up: the upscale is the blur, and
  it costs nothing. Map the "blur" dial to the copy's resolution.
- Redraw a canvas only when its input changed. A paused film needs no frames.
- Measure with `check_page.js` (`idle fps`) before and after anything decorative. Headless
  rendering is slower than a real GPU, so compare runs with each other; do not treat the
  absolute number as real-device performance.

## Layout checks that catch real bugs

- No horizontal page scroll at 390px. Give flex and grid children that hold text
  `min-width: 0`.
- Count text sizes in the first viewport at each breakpoint. Card titles and button labels
  should reuse the paragraph size with a heavier weight.
- Hit targets of 40px or more for pointer, 44 for touch. A slider drawn as a 4px track still
  needs a 40px-tall hit box.
- An absolutely positioned decorative layer paints above normal-flow content. Give its parent
  `isolation: isolate` and the layer `z-index: -1`.
- `prefers-reduced-motion`: start paused, drop ripples, use critically damped springs.

## Test with touch, not only a mouse

A transition can pass every test with a mouse and fail with a finger. For anything meant for
phones, run `check_interrupt.js` a second time with `--touch` (phone viewport, touch taps), and
try it on a real device when one is available. Report which input types were tested.

## Scripts you write during the work

Build and check scripts that you hand over must run on the user's machine. Do not reference
the skill's install path from them; inline `ui-kit.js` into the page, and take file paths as
arguments or relative to the script.

## Debug surface placement

A floating debug button covers content on phones. Put the entry point in the page header (it
scrolls away) and add a keyboard shortcut; the panel itself can be fixed once open. On phones,
cap the panel at under half the viewport height so the thing being tuned stays visible.
