# Motion and interaction

Steps 4 and 6 of the loop. The standard is simple to state: the user's thought can be
interrupted at any moment, so the UI must be interruptible at any moment. A UI that makes the
user wait for its animation has failed, however good the animation looks.

## Sketch states before building

For each main interaction, draw plain coloured boxes and arrows. No visual design. The sketch
must show:

- the start state and the end state,
- what the element does while it is being dragged,
- where it lands on release, for both a slow and a fast release,
- what happens on an interruption: a tap elsewhere mid-animation, a reverse mid-animation, a
  second finger-down mid-animation.

Example in words: tap the red box, it opens; while it closes after a swipe down, tap the blue
box; blue opens from wherever the sheet currently is. A typical sheet has five states (closed,
opening, open, dragging, closing), and **every arrow keeps the current position and velocity**.
Put the sketch in the design sheet (an SVG, a Mermaid state diagram, or ASCII boxes). The same
picture is readable by the human and by an agent, which is why it beats a paragraph of
adjectives.

For complex visuals (terrain, physics, shaders), do not generate the final look in one step.
Build an intermediate representation of the structure first (a height map before the grass),
confirm it, then build on top. Split work into subtasks that can each be judged alone.

## Interruptibility

Rules:

1. Every animation accepts input while it runs. Input lock time is zero. Never set
   `pointer-events: none`, `disabled`, or an "isAnimating" guard to keep the user out until an
   animation completes.
2. A new target starts from the **current** position and velocity. Cancelling does not jump to
   the start or the end.
3. A dragged element follows the pointer with no lag (set the position directly; do not animate
   toward the finger). On release it keeps the release velocity.
4. Nothing is queued. Twenty rapid taps end in the state of the last tap, with no animations
   replaying afterwards.

The mechanism that gives all four is the same on every platform: **animate with springs whose
state is (position, velocity, target), and express every change as a new target.** Fixed-duration
keyframes fail rule 2 because they have no velocity to continue from.

Continuity when the reference changes: if an animated element is defined relative to something
that can change mid-flight (a sheet that grows out of card A, and the user taps card B while it
is closing), a naive switch teleports the element. Compute an offset that keeps the on-screen
rect identical at the moment of the switch, then ease that offset to zero starting with zero
velocity.

### The four tests

Run all four on every interactive transition. All must pass.

1. **Interrupt tap.** While it opens, tap something else. The other thing responds at once.
2. **Reverse.** While it closes, trigger open again. It turns around smoothly: no jump, no
   restart from the beginning.
3. **Drag reversal.** Drag part of the way, then drag back. The element stays under the
   pointer the whole time; no animation takes it away.
4. **Rapid taps.** Hammer the trigger. State stays consistent and nothing replays later.

On the web, `scripts/check_interrupt.js` automates these and reports the largest single-frame
jump. In SwiftUI, run them by hand with slow animations enabled (see `swiftui.md`). Report the
result of each test, and say which were automated and which were manual.

## Scroll

Use native scrolling. No scroll-jacking, no smooth-scroll library, no changed scroll speed or
inertia, no custom scrollbar that alters behaviour. Effects may read the scroll position; they
may not interfere with it. A custom gesture that shares the scroll axis must yield to the
scroll (see the platform notes for how). The attitude is "enter politely and quietly": the UI
never takes control away from the user.

## Cards and sheets

- The **whole card** is the target. A card that opens only from a small icon or text link
  fails.
- Details open as a **sheet at about 90% of the screen**, growing from the card. The page
  behind recedes one step (scale about 0.94, plus a dim). Not a full-screen takeover.
- Inside the sheet, a **horizontal swipe moves to the sibling** item (the next card in the same
  chapter). Nobody should close and reopen to see the neighbour.
- The sheet closes by every natural route for the context: drag down, tap the backdrop, a close
  control, and Escape on the web.
- While a sheet is open the page behind is inert; the moment the sheet starts closing, the page
  accepts input again (this is what makes test 1 pass).

## Carousels

- Input: drag, swipe, trackpad, horizontal wheel, and arrow keys. A carousel that moves only by
  buttons fails.
- During a drag the track follows the pointer. On release: momentum, then snap. Project the
  landing point from the release velocity and scale that projection by a tunable **pull boost**
  so a fast flick travels further.
- Past either end, apply rubber-band resistance, not a hard stop.
- Vertical scroll over the carousel stays native page scroll.
- Optional signature candidate: on release, pass a small staggered impulse to neighbouring
  cards so the energy visibly ripples outward.
- Plan the phone variant from the start (a stack, or a narrower card), not as an afterthought.

## Response speed

- Hover and focus feedback appears on the first frame, and never later than about half a
  second. Any effect that needs the user to wait to understand it will be missed.
- If one moment matters, show only that moment. Cut the lead-in and the aftermath.

## Signature and showstopper

- Choose **one signature micro-interaction** per product: the small landing or reaction people
  would remember. It gets dedicated effort. The test is organic physics: does it look alive?
  Uniform speed and uniform spacing look mechanical. Use a stagger (tens of milliseconds per
  element) and a decaying amplitude.
- Choose **one or two showstoppers** per screen. Every other motion is quiet and exists to
  support them.
- This detail is evidence of quality, not decoration. It is the last thing to cut.

## Native apps

- Gesture, animation and haptics are features with the same standing as any other feature, not
  finishing touches.
- Prefer the platform's standard gestures and components. Go custom only for a reason the user
  will feel.
- Fire haptics at state boundaries only (a snap, a landing, crossing a threshold), never
  continuously.
- Launch and transition performance is part of design quality. Measure it.

## Reduced motion

Respect the system setting: replace springs that overshoot with critically damped ones, drop
ripples and parallax, and do not autoplay. The interaction model stays the same; only the
flourish goes.
