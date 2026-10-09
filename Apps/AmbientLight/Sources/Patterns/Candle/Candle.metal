#include <metal_stdlib>
#include "../AmbientFog/CandleColorTable.h"
using namespace metal;

/// Spreads one candle flame's light across the surface.
///
/// The flame's timing, intensity and warmth come from the CPU-side
/// `CandleFlame` model once per frame. The whole surface shares that single
/// source, so the shader only shapes its light and converts temperature to
/// color. `exposure` is a headroom-tagged linear gray; its value is the
/// full-scale output and its tag is what lets SwiftUI render in EDR.
[[ stitchable ]] half4 candleFlame(
  float2 position,
  half4 currentColor,
  float2 size,
  float temperatureKelvin,
  float intensity,
  float2 sway,
  float glowSize,
  half4 exposure
) {
  float2 point = (position / max(size, float2(1.0f)) - 0.5f) * 2.0f - sway;
  point /= float2(0.74f, 0.96f) * max(glowSize, 0.1f);
  float radiusSquared = dot(point, point);
  float lightField = 0.7f * exp(-2.6f * radiusSquared)
    + 0.3f * exp(-0.7f * radiusSquared);

  // The table is normalized so its largest channel is 1, so the brightest
  // channel never exceeds the exposure the display can currently show.
  float3 color = candleColor(temperatureKelvin);
  float radiance = float(exposure.r) * saturate(intensity) * lightField;
  return half4(half3(color * radiance), 1.0h);
}
