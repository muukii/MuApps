# Candle colorimetry

Amber Fog models warm candle illumination with Planckian color and authored,
correlated flicker. It does not simulate combustion or reproduce measured room
illuminance.

## Color contract

1. Compute relative Planck spectral radiance using the exact SI values of h, c,
   and k. The common 2hc² scale cancels during normalization.
2. Integrate 360–830 nm at 1 nm against the CIE 1931 2° observer using endpoint
   half weights. No white balancing or chromatic adaptation to neutral is used:
   the warm illuminant is the color to reproduce.
3. Convert XYZ to extended-linear sRGB using the ICC characterization matrix.
4. Normalize all three components by the same peak value. A generated 25 K table
   covers 1400–3000 K, including margins around the 1600–2800 K user range.
5. Interpolate in linear light. The authored source signal drives a small change
   in temperature together with intensity and light spread.
6. Scale RGB uniformly within the available EDR headroom. Render the shader in
   SwiftUI's `.extendedLinear` working space. SwiftUI handles display conversion.
   The exposure reaches the shader as a headroom-tagged color
   (`LightExposure`); without that tag SwiftUI keeps the layer in standard
   dynamic range and clips the light at SDR white.

Below approximately 1900 K, a Planckian color can have a negative blue component
in extended sRGB while remaining inside Display P3. Clamping that component in
working space changes its chromaticity, so the table and shader retain it. A
physical sRGB display cannot reproduce every color in this temperature range;
its final gamut conversion is a display limitation, not a second color formula.

Brightness is a relative screen-light control, not a calibrated candela or nits
setting. Night Shift, True Tone, display profile, surrounding light and available
EDR headroom influence the observed light.

## Regeneration and verification

From the repository root:

```sh
python3 Apps/AmbientLight/Tools/Colorimetry/generate_candle_colors.py
python3 Apps/AmbientLight/Tools/Colorimetry/generate_candle_colors.py --check
swift Apps/AmbientLight/Tools/Colorimetry/verify_candle_shader.swift
```

The generator pins the original CSV by SHA-256, checks the nominal Illuminant A
chromaticity at 2856 K, and compares every intermediate kelvin with spectral
integration in CIE 1960 uv. The maximum permitted interpolation/conversion error
is 0.00001. The source data and derived table use CC BY-SA 4.0; attribution is
also bundled as `Sources/Resources/CandleColorCredits.txt`.

The Swift verifier requires macOS and Metal. It compiles and executes the actual
production shader with its generated table, linking the stitchable function into
a compute pipeline. It checks 20,277 samples for finite output, valid Display P3
values, the scalar headroom bound, zero-brightness black and time-invariant zero
flicker. A two-minute trace at 60 Hz checks the default motion's variation and
frame continuity. These checks verify shader output, not the physical display's
calibration or SwiftUI's final composition; review those separately on screen.

## Sources

- [CIE 1931 observer data](https://cie.co.at/datatable/cie-1931-colour-matching-functions-2-degree-observer), CIE 2019, DOI 10.25039/CIE.DS.xvudnb9b.
- [CIE metadata, checksums and license](https://files.cie.co.at/CIE_xyz_1931_2deg.csv_metadata.json).
- [ICC sRGB characterization](https://registry.color.org/rgb-registry/files/sRGB.pdf), conversion matrix in section A.7.
- [Apple: extended-linear sRGB working space](https://developer.apple.com/documentation/swiftui/colorrenderingmode/extendedlinear).
- [NIST: color-temperature background](https://nvlpubs.nist.gov/nistpubs/Legacy/MP/nbsmiscellaneouspub114.pdf), approximate candle/kerosene flame reference near 1900 K. Actual flames vary; the default is a product choice.
