# Dusklit 1.1 screenshots

Uploaded to version 1.1 in App Store Connect on 2026-12-28, replacing the
Calm Light images there. Version 1.0 keeps its own images.

- `raw/`: captures of the Debug build on iPhone 18 Pro Max and iPad Pro 13-inch
  simulators (iOS 27.2). The sky is staged for Tokyo with the
  `-CalmLightSkyDate`, `-CalmLightSkyLatitude` and `-CalmLightSkyLongitude`
  launch arguments.
- `en-US/`, `ja/`: store artwork, 1242 × 2688 for iPhone and 2064 × 2752 for iPad.
- `compose.swift`: builds the artwork from `raw/`. The device frame, Dynamic
  Island, background and text are drawn; the screen is the capture. To rebuild,
  run `swift compose.swift .` in this folder.

The app interface is English in both languages. HDR does not show in these images.
