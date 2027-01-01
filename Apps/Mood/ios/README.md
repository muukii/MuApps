# Mood for iPhone

Run `mise build Mood` from the repository root. Open `MuApps.xcworkspace`
and run the **Mood** scheme. In a Debug simulator build, add the launch
argument `-SimulatedCamera` for a moving color chart that supports preview,
recording and still capture. A physical iPhone uses its own camera.

## Replacing the sample Looks

1. Put the new `.cube` files in [Resources/Looks](Resources/Looks).
2. Update [manifest.json](Resources/Looks/manifest.json) in picker order.
   Keep the same ID when updating a Look so existing selections still work.
   Set the input and output color spaces to match the LUT and set
   `contentDigest` to the lowercase output hash from `shasum -a 256 <file>`.
3. Update the expected names and color checks in
   [BundledLookLibraryTests](Tests/MoodTests/BundledLookLibraryTests.swift)
   and run the **MoodTests** scheme. These tests load the resources inside
   the built app and render pixels through the shared pipeline.

See the [camera specification](docs/SPECIFICATION.md) for save behavior.
