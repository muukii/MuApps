# Dials: expose parameters and structure

Step 7 of the loop, and the place to come when stuck. Tuning by conversation is slow and lossy:
"a bit snappier" becomes a guess, the guess is rebuilt, and the human compares it from memory.
Put the values on a panel and let the human move them while watching the result.

## The panel

Build it as soon as the first interaction works, not at the end.

- **Debug only, and separate.** It lives in the playground or in its own debug-only file. It
  never ships, the product's views and models never read from it directly (they read constants
  that a debug build may override in one place), and in a product codebase the product UI has
  no button that opens it (a playground page may carry its own entry point). Previews and tests
  use the constants, not persisted dial overrides.
- **Every tunable value has a name** that matches the constraint sheet (`spring.sheet`
  stiffness, `drag.resistance`), a range, a step and a visible current value.
- **Changes apply live**, with no reload, and persist locally so a session can be resumed.
- **Copy values.** One control copies all current values as text, so they can be pasted back
  into the sheet.
- **Reset.** One control returns to the sheet's values.

What to expose (choose per project):

| Group | Values |
| --- | --- |
| Motion | spring stiffness and damping per named spring, durations, drag resistance, dismiss threshold, pull boost, stagger interval, ripple amplitude and decay |
| Visual | blur amount, background scale and opacity, shadow strength and offset, how strongly a gradient follows content |
| Layout | gap, padding, image share, snap threshold |

## Structure toggles

The second purpose of the panel is to **show what is underneath**, because a generated
implementation can look right while being wrong (a terrain map that is skewed, 217,000 blades of
grass with only three distinct heights). Add toggles for:

- **Grid overlay:** the column grid drawn over the page.
- **Hit areas:** every interactive target outlined, so small or overlapping targets show.
- **State readout:** a live text display of each interaction's state machine (state name,
  progress, velocity, target). This is what makes an interruption bug obvious in one look.
- **Slow motion:** run the springs at about 0.2× so reversals and hand-offs can be watched.
- Anything domain-specific: the height map, the collision shapes, the layer stack.

## Closing the loop

When the human settles on values:

1. Copy them from the panel.
2. Write them into the constraint sheet, replacing the old ones, and into the code's defaults.
3. Fold the panel away.

Do not finish with the panel acting as the only record of the design.

## When stuck

If the result does not match the intent, do not answer with a stronger prompt. Suspect these in
order:

1. **The underlying structure.** Turn on the structure toggles and look. Is the intermediate
   representation (grid, state machine, height map) actually what was intended?
2. **A missing dimension in the instruction.** Light source, shadow, depth, a state that was
   never specified. Models fill unspecified dimensions with the average.
3. **A decomposition that is too coarse.** Split the task into parts that can each be judged
   alone (terrain, lighting, subject) and do them one at a time.

**Second-agent diagnosis.** If still stuck, give a different agent the source material and a
screenshot of the current output, and ask only: "Why do you think the implementing agent does
not understand this? Which dimension of the instruction is missing?" Ask for diagnosis, not
code. Rewrite the instruction from the answer.

**Copy to learn.** When an interaction feels wrong and you cannot say why, rebuild an excellent
existing one to find out how it works. Many attempts are normal (a faithful carousel can take
dozens). Keep a one-line log of what each attempt changed, so no attempt is repeated.

## Minimum for a small task

Even for one component: expose its two or three motion values and a state readout. That is
enough to tune by hand and to see interruption bugs.
