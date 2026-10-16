#include <metal_stdlib>
#include "CandleColorTable.h"
using namespace metal;

/// Deterministic samples, without a shared random state or repeating sine wave.
static inline float candleHash(uint index) {
  index ^= index >> 16;
  index *= 0x7feb352du;
  index ^= index >> 15;
  index *= 0x846ca68bu;
  index ^= index >> 16;
  return float(index >> 8) / 16777215.0f;
}

/// Quintic interpolation keeps value, velocity and acceleration continuous.
static inline float candleNoise(float time, uint seed) {
  float cell = floor(time);
  float fraction = time - cell;
  float blend = fraction * fraction * fraction
    * (fraction * (fraction * 6.0f - 15.0f) + 10.0f);
  return mix(candleHash(uint(cell) + seed), candleHash(uint(cell) + seed + 1u), blend);
}

/// A single candle source drives exposure, warmth and a small movement of its glow.
/// The timing is an authored stochastic model of candle illumination, not a
/// combustion simulation. All temporal variation vanishes at zero flicker.
/// `exposure` is a headroom-tagged linear gray carrying the display headroom
/// the light may use; the tag is what lets SwiftUI render it in EDR.
[[ stitchable ]] half4 ambientFog(
  float2 position,
  half4 currentColor,
  float2 size,
  float time,
  float temperatureKelvin,
  float flickerAmount,
  float brightness,
  half4 exposure
) {
  float headroom = float(exposure.r);
  float amount = saturate(flickerAmount);
  float slow = candleNoise(time * 0.37f, 17u) * 2.0f - 1.0f;
  float body = candleNoise(time * 1.7f, 193u) * 2.0f - 1.0f;
  float flutter = candleNoise(time * 7.3f, 811u) * 2.0f - 1.0f;
  float air = candleNoise(time * 0.46f, 3251u);
  float dip = smoothstep(0.68f, 0.96f, air)
    * (0.6f + 0.4f * candleNoise(time * 2.4f, 5821u));

  // Slow changes carry most of the motion; brief irregular dips remain shallow.
  float intensity = 1.0f + amount
    * (0.13f * slow + 0.08f * body + 0.035f * flutter - 0.14f * dip);
  float warmthVariation = amount * 80.0f
    * (0.6f * slow + 0.35f * body + 0.05f * flutter - 0.5f * dip);

  float2 drift = amount * float2(
    0.025f * slow + 0.012f * body,
    0.016f * (candleNoise(time * 0.23f, 7331u) * 2.0f - 1.0f)
  );
  float spread = 1.0f + amount * (0.04f * slow + 0.025f * body);
  float2 point = (position / max(size, float2(1.0f)) - 0.5f) * 2.0f - drift;
  point /= float2(0.8f, 0.94f) * spread;
  float radiusSquared = dot(point, point);
  float lightField = 0.72f * exp(-2.4f * radiusSquared)
    + 0.28f * exp(-0.65f * radiusSquared);

  float3 color = candleColor(temperatureKelvin + warmthVariation);
  // The source cannot exceed 1.245. Reserve that headroom uniformly instead of
  // clipping channels, which would turn a bright warm light yellow or white.
  float radiance = saturate(brightness) * max(headroom, 1.0f) / 1.245f
    * intensity * lightField;
  return half4(half3(color * radiance), 1.0h);
}
