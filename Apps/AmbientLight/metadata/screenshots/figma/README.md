# Calm Light — editable Figma artwork

## iPad 13-inch artwork

[iPad artwork and downloads](ipad-13/README.md) contains five Japanese and five
English frames at **1032 × 1376**, exported at **2× to 2064 × 2752**. It uses
native iPad captures and editable tablet bezels, with current iPhone copy and
colors. The ten saved JPEGs, ZIP integrity, and rendered layout were verified.

The sections below describe the earlier iPhone artwork and its saved exports.
At the iPad addition, the live English iPhone frames had been changed to 2× PNG
export settings; those user edits were preserved. The existing iPhone ZIP still
contains the previously verified JPEGs.

## Design file

[AmbientLight.app — App Store artwork](https://www.figma.com/design/t6usLUqmrXjI8IZsllRYLZ/AmbientLight.app?node-id=6-5)

Created on 2026-09-27. The supplied `土台` frame (`1:4`) and artwork were
rescaled in place to the requested @2x design size. Original content and
component connections are preserved.
The new artwork is under `Calm Light · App Store artwork` (`6:5`).

- Japanese row: `6:6`; English row: `6:102`.
- Five subjects per language: Amber Fog, Aurora, Color Tide, Fine Tune, Timer.
- Each frame and the supplied base are **621 × 1344**.
- Each frame has a **2× sRGB JPEG export** setting: **1242 × 2688**.
- Headlines, descriptions and backgrounds are editable Figma layers.
- Phones are instances of the supplied `iPhone Bezel · Farg Container` component.
  Its mask, Slot and Screen structure is preserved, with the phone at
  x=88.1109, y=381, width=444.7781, height=928.5.
  Replacement Screen rectangles are 411.99 × 895.71. The base has a 2× PNG
  export setting; the ten store frames have 2× JPEG settings.
- The screenshot image fills reuse the verified Release 1.0 (11) captures in
  `../en-US/iphone-6.9/`. They are real app captures, with English app UI in both
  marketing languages. The supplied bezel depicts an iPhone 16 Pro; the source
  captures are from the iPhone 18 Pro Max Simulator. This is a marketing
  composition and does not represent a new capture on the bezel's device.
- Japanese copy uses Noto Sans JP; English copy uses SF Pro. The app-name label
  uses Inter, as in the supplied base. Text is not outlined or rasterized.

The [copy draft](../figma-copy.md) records the drafted text and feature evidence.
The live English frames now contain headlines only; their existing removal of
description layers was preserved. Japanese frames retain descriptions.
App Store Connect has not been updated.

## Verification status

- [Download all ten JPEGs](Calm-Light-App-Store-Figma-2x.zip), or use the files
  in [exports](exports/). The ZIP also contains the preview and Figma report.
- [Preview](preview.png) was inspected as a complete grid; the Japanese Amber
  Fog export was also inspected at a larger size. No text overlap remains.
- [Figma verification](figma-verification.json): ten 621 × 1344 frames, 2× export,
  unchanged text/image content, and phone descendants matching the scaled main
  component. This report records the final idempotent verification pass.
- [Saved-file validation](export-validation.json): ZIP CRC passed, and all ten
  JPEGs are 1242 × 2688, RGB, without alpha. SHA-256 hashes are recorded.
- The @2x correction scales the original artwork by 1.5. Slot replacement
  Screen rectangles required a separate resize; their image hashes are unchanged.
  Text height was recomputed to fix the prior overlap between two-line Japanese
  headings and captions. Current text and layer IDs remain intact.

The design was created through Figma Desktop with a local, network-disabled
helper after the Figma MCP Starter call quota was reached. The helper source is
retained under `.tmp/ambientlight-figma-plugin/`, with its running copy at
`/private/tmp/AmbientLight-Store-Artwork-20260927/`.
