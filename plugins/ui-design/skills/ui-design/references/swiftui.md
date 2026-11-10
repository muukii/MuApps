# Building in SwiftUI

Patterns and pitfalls for steps 6 and 7 on iOS, iPadOS and macOS. Check the project's
deployment target before using an API marked with a version below, and follow the project's own
coding guide and design system first; this file fills gaps.

## Tokens first

Express the constraint sheet as Swift constants before writing views: a spacing enum or
namespace (`Spacing.s4 = 16`), radius steps, a small set of text styles, colour assets with
light and dark values, and named animations. Views use tokens and never raw numbers.

- **Type and Dynamic Type.** Build the three sizes on text styles (`.largeTitle`, `.body`,
  `.caption`) or scale custom sizes with `@ScaledMetric` / `Font.custom(_:size:relativeTo:)`.
  "Three sizes per viewport" means three roles; they all scale with the user's setting.
- **Concentric radii.** For nested rounded shapes use `inner = outer − inset`. On recent OS
  versions `ContainerRelativeShape` gives the container-matched corner inside widgets and
  similar containers; elsewhere compute it from the tokens.
- **Safe areas** are part of the sheet. Decide per screen what ignores them (backgrounds) and
  what never does (controls, text).

## Interruptibility

SwiftUI springs are interruptible and additive by default: changing state inside
`withAnimation(.spring…)` while a previous animation runs retargets from the current value and
keeps velocity. Design with that, and avoid the things that defeat it:

- Use spring animations (`.spring(duration:bounce:)`, `.snappy`, `.smooth`, `.bouncy`, or
  `.interpolatingSpring`) for state changes. Easing curves with a fixed duration restart from
  zero velocity when interrupted, which shows as a hitch.
- Do not gate input on completion. No `allowsHitTesting(false)` or `disabled(true)` "until the
  animation ends", and no logic that waits in a `withAnimation` completion handler before the
  next tap is accepted. Completion handlers are for cleanup, not for unlocking the UI.
- Drive gesture transitions from the gesture's **current value**, not from a boolean that flips
  at the end.

### Drag that hands off velocity

```swift
@State private var offset: CGFloat = 0          // settled position
@GestureState private var drag: CGFloat = 0     // live translation; resets on end or cancel

var body: some View {
  Card()
    .offset(y: offset + drag)                    // follows the finger exactly: no animation here
    .gesture(
      DragGesture()
        .updating($drag) { value, state, _ in state = value.translation.height }
        .onEnded { value in
          let projected = offset + value.predictedEndTranslation.height   // position plus momentum
          let target: CGFloat = projected > Dismiss.threshold ? Dismiss.distance : 0
          let distance = target - (offset + value.translation.height)
          let relativeVelocity = distance == 0 ? 0 : value.velocity.height / distance
          offset += value.translation.height     // keep the released position, then animate from it
          withAnimation(.interpolatingSpring(stiffness: Motion.sheetStiffness, damping: Motion.sheetDamping,
                                             initialVelocity: relativeVelocity)) {
            offset = target
          }
        }
    )
}
```

Points that matter:

- The live translation is applied without animation, so the view stays under the finger.
- The settled offset is updated to the release position before animating, so there is no jump
  when `@GestureState` resets.
- The decision uses `predictedEndTranslation` (position plus momentum), so a quick flick
  dismisses from anywhere. `value.velocity` is available from iOS 17.
- `@GestureState` also resets on cancellation, which covers the system taking the gesture.
- A new touch during the settle animation simply starts a new drag from the presented
  position, because nothing is locked.

### Sheets, zoom and siblings

- Prefer system presentations. `.sheet` with `presentationDetents` is interruptible, respects
  the swipe-down gesture and accessibility, and costs nothing. Go custom only for a reason the
  user will feel.
- For "the card grows into the detail" on iOS 18 and later, use
  `matchedTransitionSource(id:in:)` on the card with `.navigationTransition(.zoom(sourceID:in:))`
  on the destination. It is gesture-driven and reversible. The order of modifiers on the source
  matters: apply the transition source to the view whose shape should zoom, and check that
  visual modifiers such as backgrounds, glass effects and clip shapes sit where the transition
  expects them, or the zoom starts from the wrong rect.
- For sibling navigation inside a detail, use a horizontally paging container
  (`TabView` with the page style, or a `ScrollView(.horizontal)` with
  `.scrollTargetBehavior(.paging)` on iOS 17 and later) so swiping moves to the next item
  without closing.
- Offer every natural way out: swipe down, the system back gesture, and a visible close
  control.

## Scroll and carousels

- Keep `ScrollView` standard. Do not reimplement inertia or intercept scrolling.
- For a carousel, use a horizontal `ScrollView` with `.scrollTargetLayout()` and
  `.scrollTargetBehavior(.viewAligned)` (iOS 17 and later). That gives native momentum, snap,
  rubber banding, trackpad and keyboard support. A hand-rolled `DragGesture` carousel loses
  these and conflicts with vertical scrolling.
- Scroll-linked effects read position (`scrollTransition`, `onScrollGeometryChange`,
  `visualEffect`); they never write it.
- A custom drag inside a scroll view competes with the scroll gesture. Give it a minimum
  distance, restrict it to the other axis, or attach it to a dedicated handle.

## Standard components first

`List`, `NavigationStack`, `.sheet`, `.swipeActions`, `ContentUnavailableView` and the system
controls carry behaviour that takes real work to rebuild: swipe to delete, edit mode, selection,
keyboard and pointer support, accessibility, and correct Dynamic Type layout. Start from them.
Replacing `List` with `ScrollView` + `LazyVStack` to get a custom row animation gives all of
that up; do it only when the user will feel the gain, and state what was lost. A screen built
from standard parts with tokens and good springs usually beats a custom one.

## Whole targets

A row or card that opens something is a `Button` or `NavigationLink` wrapping the whole view,
with `.contentShape(.rect)` (or a rounded shape) so transparent areas respond, and a plain or
custom button style for press feedback. Controls are at least 44 by 44 points; enlarge small
glyphs with padding plus `contentShape`, not by scaling the glyph.

## Haptics

Fire feedback at state boundaries only: a detent snap, a landing, a threshold crossed during a
drag. Use `.sensoryFeedback(_:trigger:)` (iOS 17 and later) tied to the state that changes, or
a feedback generator prepared in advance. Never fire continuously while dragging.

## Signature interaction

Use `PhaseAnimator` or `KeyframeAnimator` (iOS 17 and later) for a short choreographed moment,
and per-item delays for stagger (`.animation(.spring.delay(Double(index) * Motion.stagger), value:)`).
Keep the stagger interval and the decay on the dials. Everything outside the signature uses
the plain project springs.

## Dials in a debug build

```swift
#if DEBUG
@Observable final class Dials {
  static let shared = Dials()
  var sheetStiffness = 260.0
  var sheetDamping = 26.0
  var dismissThreshold = 0.7
  var showGrid = false
  var showHitAreas = false
  var showState = false
  var summary: String { "sheetStiffness: \(sheetStiffness), sheetDamping: \(sheetDamping), dismissThreshold: \(dismissThreshold)" }
}

struct DialsPanel: View {
  @Bindable var dials = Dials.shared
  var body: some View {
    Form {
      Section("Sheet") {
        LabeledContent("Stiffness \(Int(dials.sheetStiffness))") { Slider(value: $dials.sheetStiffness, in: 60...600, step: 10) }
        LabeledContent("Damping \(Int(dials.sheetDamping))") { Slider(value: $dials.sheetDamping, in: 8...60, step: 1) }
      }
      Section("Structure") {
        Toggle("Column grid", isOn: $dials.showGrid)
        Toggle("Hit areas", isOn: $dials.showHitAreas)
        Toggle("State readout", isOn: $dials.showState)
      }
      Button("Copy values") { UIPasteboard.general.string = dials.summary }
    }
  }
}
#endif
```

- Read motion values through one accessor that returns the dial in debug builds and the
  constant in release builds, so no dial code ships.
- Keep the dials type and the panel in their own file, entirely inside `#if DEBUG`. Models and
  business logic never read a dial; only the motion and layout accessors do.
- Present the panel from a debug-only entry point that is not part of the screen's own UI: the
  shake gesture, a hidden long press, or a dedicated `#Preview`. Do not persist overrides that
  silently change what other previews and builds show.
- Structure toggles: draw the column grid in an `.overlay`, outline hit areas with a debug
  modifier that strokes `contentShape`, and show a small text overlay with the interaction's
  state, progress and velocity.
- **Slow motion** for the four interruption tests: Simulator → Debug → Slow Animations, or set
  the window layer's `speed` to 0.2 in a debug build.
- When values settle, copy them, write them into the constants and the constraint sheet, and
  remove nothing else.

## Variations

Generate the legal set from a variant value type (see `variations.md`) and show them in a
debug-only grid screen, or in one `#Preview` that lays out every variant for a single
screenshot. Compare on a device or simulator. Use real content and both colour schemes.

## Checks before the gate

- Run the four interruption tests by hand with slow animations on, on a device if possible;
  touch and simulator pointer differ.
- Largest and smallest Dynamic Type sizes, light and dark, a small phone and a large one.
- VoiceOver reaches the primary action, and custom gestures have an accessible alternative.
- Reduce Motion: read `@Environment(\.accessibilityReduceMotion)` and replace bounce and
  parallax with a plain fade or a critically damped spring.
- Measure launch and first-transition time; treat regressions as design bugs.
- State in the report which of these were done and which were not.
