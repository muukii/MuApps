# Calm Light — Figma screenshot text draft

Status: `review_required`. Prepared 2026-09-27 for five editable screenshot
frames in the existing AmbientLight.app Figma file. Not approved or uploaded
to App Store Connect. These are direct feature headings and captions, not a
completed catch-copy selection/handoff run.

Current template: 621 × 1344, exported at 2× to 1242 × 2688. The title
area is 525 × 132 at 48 px / 66 px line height; Japanese body text is
21 px / 34.5 px line height, and the app label is 24 px. Explicit line breaks
are preserved. The shared app label is **Calm Light** in both languages.
The current English Figma frames omit the drafted body text below; those
existing edits were preserved during the @2x correction. The English body
copy remains here as a draft reference.
The captured app interface remains English in the Japanese version.

## 1. Amber Fog — hero

Capture: `en-US/iphone-6.9/02-amber-fog.jpg`

### Japanese

Title:

```text
あたたかな光を、
画面いっぱいに。
```

Body:

```text
ろうそくのように揺らぐAmber Fog。
タップで操作を表示できます。
```

### English

Title:

```text
Warm light.
Across your screen.
```

Body:

```text
Candlelike flicker in Amber Fog.
Tap the screen to show controls.
```

Facts: F1, F2. The title refers to the warm rendered scene, not calibrated room
illumination or a claim that the app replaces a physical lamp.

## 2. Aurora

Capture: `en-US/iphone-6.9/03-aurora.jpg`

### Japanese

Title:

```text
流れる光を、
好きな色で。
```

Body:

```text
Auroraの色と動きを調整。
光の帯が画面を流れます。
```

### English

Title:

```text
Flowing light.
Colors you choose.
```

Body:

```text
Adjust Aurora's colors and motion.
Watch ribbons move across the screen.
```

Facts: F3. Color choice is supported by the three scene color controls. The
caption does not imply saved color presets.

## 3. Color Tide

Capture: `en-US/iphone-6.9/04-color-tide.jpg`

### Japanese

Title:

```text
移ろう色で、
画面を満たす。
```

Body:

```text
Color Tideの色と模様が変化。
動く速さや鮮やかさも調整できます。
```

### English

Title:

```text
Shifting color.
Across your screen.
```

Body:

```text
Shape Color Tide's pattern and pace.
Adjust its colors and saturation.
```

Facts: F1, F4. This capture shows the scene with its controls hidden; the copy
describes the scene's existing adjustment controls without implying that the
controls are visible in this image.

## 4. Fine Tune — Amber Fog

Capture: `en-US/iphone-6.9/05-fine-tune.jpg`

### Japanese

Title:

```text
光の表情を、
細かく調整。
```

Body:

```text
色温度、揺らぎ、明るさ。
Amber Fogを好みの光に。
```

### English

Title:

```text
Fine-tune
your warm light.
```

Body:

```text
Adjust Amber Fog's color temperature,
flicker, and brightness.
```

Facts: F2. These are Amber Fog's controls. Brightness changes the rendered
scene, not the system screen-brightness setting. Adjustments are temporary
session state; the text makes no persistence claim.

## 5. Timer

Capture: `en-US/iphone-6.9/06-timer.jpg`

### Japanese

Title:

```text
光の時間を、
好みの長さに。
```

Body:

```text
15分、30分、1時間から選択。
時間になると光が消えます。
```

### English

Title:

```text
Set a timer.
Let it count down.
```

Body:

```text
15 minutes, 30 minutes, or 1 hour.
The light turns off when the timer ends.
```

Facts: F5. The choices are fixed presets. The caption makes no claim about
custom duration entry, automatic device locking, sleep quality, or health.

## Source facts

| ID | Fact | Implementation |
| --- | --- | --- |
| F1 | Light scenes render across the screen; a tap reveals the interface, which hides again after inactivity. | [ContentView.swift](../../Sources/ContentView.swift), [Display.swift](../../Sources/Display.swift) |
| F2 | Amber Fog provides a warm candlelike scene with Color Temperature, Flicker, and Brightness controls. | [PatternAmbientFog.swift](../../Sources/Patterns/AmbientFog/PatternAmbientFog.swift), [LightScene.swift](../../Sources/LightScene.swift) |
| F3 | Aurora renders moving ribbons and offers three color controls, speed, height, and flow direction. | [PatternAurora.swift](../../Sources/Patterns/Aurora/PatternAurora.swift), [LightScene.swift](../../Sources/LightScene.swift) |
| F4 | Color Tide renders animated colors/patterns and provides motion speed, pattern, base color, and saturation controls. | [PatternPlasma.swift](../../Sources/Patterns/Plasma/PatternPlasma.swift), [LightScene.swift](../../Sources/LightScene.swift) |
| F5 | Timer presets are 15 minutes, 30 minutes, and one hour. Expiration covers the light with a black resting screen and allows normal automatic sleep. | [LightTimer.swift](../../Sources/LightTimer.swift), [ContentView.swift](../../Sources/ContentView.swift), [AppContainer.swift](../../Sources/AppContainer.swift) |

These facts describe the current source. Capture provenance and runtime
verification limits are recorded in [README.md](README.md). Timer expiration
and physical-device sleep/HDR were not verified by the screenshot capture run.

## Copy checks

- The installed write-product-copy skill is limited to three catch candidates
  followed by explicit selection and excludes screenshot captions. The
  write-product-description skill requires one selected catch. This file is a
  direct screenshot-caption draft; it does not claim those workflows passed.
- Apple source copy was not used as generation material. The bundled Japanese
  corpus was used only for a post-draft similarity check. Its manifest/hash
  validation passed: schema 2.1.0, SHA-256
  `3c4bedecc0ede12e0f7c095a164d681cb296703f768f9dae60f48f522c701a01`.
- All ten Japanese title/body fields were compared with 2,042 eligible
  canonical main-copy blocks after NFKC normalization and removal of
  punctuation/whitespace. There were no full-field exact matches. The longest
  contiguous overlap was the ordinary seven-character phrase
  `を表示できます`; other overlaps were six characters or fewer. This bounded
  text check does not certify originality or cover an English source corpus.
- A separate reviewer checked factual accuracy and natural language. The final
  English Fine Tune and Timer phrasing incorporates the readability corrections.
  Aurora's ribbon description is supported by the current scene summary,
  `Cool ribbons moving upward`, and its source implementation.
- Every Japanese title line is eight characters or fewer. All ten language
  variants contain exactly two title lines and two body lines. The final
  rendered text fit remains a Figma verification step.
- No audio, saved presets, health results, room-illumination measurement, or
  new functionality is claimed.
