# Dusklit 2.0 screenshots

Version 2.0 was called 1.1 when this folder was made. Retaken on 2026-12-29 for
the new morning and evening colors and the even iPad sheet margin, and uploaded
to version 2.0 in App Store Connect the same day, replacing the images of
2026-12-28. Version 1.0 keeps its own images.

- `raw/`: captures of the Debug build on iPhone 18 Pro Max and iPad Pro 13-inch
  simulators (iOS 27.2). The sky is staged for Tokyo with the
  `-CalmLightSkyDate`, `-CalmLightSkyLatitude` and `-CalmLightSkyLongitude`
  launch arguments, and the simulator runs in the Asia/Tokyo time zone.
- `en-US/`, `ja/`: store artwork, 1242 × 2688 for iPhone and 2064 × 2752 for iPad.
- `compose.swift`: builds the artwork from `raw/`. The device frame, Dynamic
  Island, background and text are drawn; the screen is the capture. To rebuild,
  run `swift compose.swift .` in this folder.

The app interface is English in both languages. HDR does not show in these images.
