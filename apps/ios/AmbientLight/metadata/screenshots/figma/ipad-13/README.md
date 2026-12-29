# Calm Light — iPad App Store artwork

[Open editable artwork in Figma](https://www.figma.com/design/t6usLUqmrXjI8IZsllRYLZ/AmbientLight.app?node-id=8-198)

Prepared on 2026-09-27 for the iPad 13-inch screenshot slot. Japanese and
English each have five subjects: Amber Fog, Aurora, Color Tide, Fine Tune,
and Timer.

- Design frames: **1032 × 1376**; export: **2× sRGB JPEG, 2064 × 2752**.
- Text, backgrounds, and the simple tablet bezel are editable Figma layers.
- Copy and colors match the current iPhone artwork. English frames retain
  headlines only; Japanese frames include descriptions.
- Screen images are native iPad Pro 13-inch (M5), iPadOS 27 Simulator captures
  from Release **1.0 (11)**, with English app UI. The 684 × 912 image area
  preserves their 3:4 aspect ratio. Source files and hashes are recorded in
  [the Figma report](figma-verification.json) and the
  [capture manifest](../../manifest.json).
- Existing iPhone layers, text, image fills, geometry, and export settings
  were preserved and compared before/after creation.

## Saved files and verification

- [Download all ten JPEGs](Calm-Light-iPad-App-Store-2x.zip), or use
  [individual exports](exports/).
- [Preview](preview.png): the complete Japanese/English grid was inspected.
  Amber Fog and Fine Tune were also inspected at a larger size. Text is
  legible without overlap; screen images render inside their bezels.
- [Figma verification](figma-verification.json): ten correctly sized frames,
  matching current iPhone copy, correct screenshot hashes, no layout warnings,
  and `originalIPhoneUnchanged: true`.
- [Saved-file validation](export-validation.json): ZIP CRC passed; all ten
  JPEGs are 2064 × 2752, RGB, without alpha. SHA-256 hashes are included.

The final preview was exported after the individual images had rendered.
The ZIP includes that preview and the Figma verification report.
These files have not been uploaded to App Store Connect.

The artwork was created in Figma Desktop using the existing local,
network-disabled helper. No application code changed for this artwork.
