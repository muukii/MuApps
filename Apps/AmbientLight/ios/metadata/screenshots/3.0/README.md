# Dusklit 3.0 screenshots

Taken on 2026-12-31 for the blue and gold evening, the Share button and the poster
sheet. Not uploaded to App Store Connect yet.

- `raw/`: captures of the Debug build of commit aaf3d46 on iPhone 18 Pro Max and iPad
  Pro 13-inch simulators (iOS 27.3), in the Asia/Tokyo time zone. The sky is staged for
  Tokyo (35.7, 139.8) with the `-CalmLightSkyDate`, `-CalmLightSkyLatitude` and
  `-CalmLightSkyLongitude` launch arguments:

  | Shot | Date | Light, frame |
  | --- | --- | --- |
  | 01-sunset1, 06-poster | 2026-10-10 16:50 | Border, Full Screen |
  | 02-noon | 2026-10-10 10:30 | Border, Full Screen |
  | 03-night | 2026-12-19 20:30 | Border, Full Screen |
  | 04-sides | 2026-10-10 17:10 | Sides, Capsule |
  | 05-panel | 2026-10-10 17:20 | Border, Full Screen |

- `en-US/`, `ja/`: store artwork, 1242 × 2688 for iPhone and 2064 × 2752 for iPad.
- `compose.swift`: builds the artwork from `raw/`. The device frame, Dynamic Island,
  background and text are drawn; the screen is the capture. To rebuild, run
  `swift compose.swift .` in this folder.

The app interface is English in both languages. HDR does not show in these images.

## Apple TV

`tv/` holds five captures of the whole screen, 3840 × 2160 without alpha, for both
languages. They come from the Debug build on an Apple TV 4K (4th generation) simulator
(tvOS 27.3), staged with the same dates as above. The controls are up in `05-controls`
because it was taken 6 seconds after launch; the others were taken after 15.
