#include "SkyLightRenderer.h"

#include <cmath>
#include <dispatch/dispatch.h>

// What `SkyLight.metal` uses of Metal, in C++. The scene itself stays in that
// one file, so the app and the widget cannot drift apart.
namespace {

using namespace simd;

using uint = unsigned int;
using float2 = simd_float2;
using float3 = simd_float3;
using float4 = simd_float4;

inline float2 makeFloat2(float x) { return simd_make_float2(x, x); }
inline float2 makeFloat2(float x, float y) { return simd_make_float2(x, y); }
inline float3 makeFloat3(float x) { return simd_make_float3(x, x, x); }
inline float3 makeFloat3(float x, float y, float z) { return simd_make_float3(x, y, z); }
inline float3 makeFloat3(float2 xy, float z) { return simd_make_float3(xy, z); }
inline float4 makeFloat4(float x) { return simd_make_float4(x, x, x, x); }
inline float4 makeFloat4(float x, float y, float z, float w) { return simd_make_float4(x, y, z, w); }
inline float4 makeFloat4(float2 xy, float2 zw) { return simd_make_float4(xy, zw); }

inline float saturate(float x) { return simd_clamp(x, 0.0f, 1.0f); }
inline float max3(float x, float y, float z) { return simd_max(x, simd_max(y, z)); }

// Metal also takes a single number where the others are vectors.
using simd::max;
using simd::mix;
using simd::pow;
using simd::step;
inline float3 max(float3 x, float y) { return simd_max(x, makeFloat3(y)); }
inline float4 max(float4 x, float y) { return simd_max(x, makeFloat4(y)); }
inline float3 mix(float3 x, float3 y, float t) { return x + (y - x) * t; }
inline float3 pow(float3 x, float y) { return simd::pow(x, makeFloat3(y)); }
inline float3 step(float edge, float3 x) { return simd_step(makeFloat3(edge), x); }

// Metal spells a vector's constructor like its type.
#define float2(...) makeFloat2(__VA_ARGS__)
#define float3(...) makeFloat3(__VA_ARGS__)
#define float4(...) makeFloat4(__VA_ARGS__)
#define device
#define M_PI_F 3.14159265358979323846f

#include "SkyLight.metal"

#undef float2
#undef float3
#undef float4
#undef device

/// Brings light of up to `exposure` times white back to white at most.
///
/// Drawn without the boost instead, blue and gold would meet in gray: the whitish
/// glow between them only exists in the boosted light. The shadows stay as they
/// are, the curve leaves them without a bend, and scaling all three components
/// alike keeps the hue.
inline simd_float3 inStandardRange(simd_float3 color, float exposure) {
  constexpr float shadow = 0.3f;
  float peak = simd_reduce_max(color);
  if (peak <= shadow) {
    return color;
  }
  float above = peak - shadow;
  float limited = shadow
    + above / (1.0f + above * (1.0f / (1.0f - shadow) - 1.0f / (exposure - shadow)));
  return color * (limited / peak);
}

/// On the curve that Display P3 shares with sRGB.
inline float encoded(float linear) {
  float x = saturate(linear);
  return x <= 0.0031308f ? 12.92f * x : 1.055f * std::pow(x, 1.0f / 2.4f) - 0.055f;
}

/// Noise around 0 like the grain of a print: specks of `cell` pixels over larger ones.
inline float grainNoise(size_t x, size_t y, size_t cell, uint32_t seed) {
  int px = int(x / cell);
  int py = int(y / cell);
  float fine = skyHash(px, py, 0, seed) + skyHash(px, py, 1, seed) - 1.0f;
  float coarse = skyHash(px / 2, py / 2, 2, seed) + skyHash(px / 2, py / 2, 3, seed) - 1.0f;
  return 0.6f * fine + 0.4f * coarse;
}

inline uint8_t byte(float value) {
  return uint8_t(saturate(value) * 255.0f + 0.5f);
}

}  // namespace

void SkyLightColors(const float *stops, float exposure, float *lights) {
  for (int i = 0; i < 15; i += 3) {
    simd_float3 light = skyStopLight(simd_make_float3(stops[i], stops[i + 1], stops[i + 2]), exposure);
    lights[i] = light.x;
    lights[i + 1] = light.y;
    lights[i + 2] = light.z;
  }
}

void SkyLightRender(
  uint8_t *pixels,
  size_t width,
  size_t height,
  size_t bytesPerRow,
  size_t wholeWidth,
  size_t wholeHeight,
  size_t left,
  size_t top,
  float displayScale,
  bool hasLitSides,
  float time,
  float day,
  simd_float4 pattern,
  simd_float4 sun,
  simd_float4 moon,
  float moonPresence,
  float borderSpread,
  bool isCapsule,
  const float *stops,
  float exposure,
  float grain,
  uint32_t grainSeed
) {
  auto scene = hasLitSides ? skyScene<SkySides> : skyScene<SkyEdge>;
  simd_float2 size = simd_make_float2(wholeWidth, wholeHeight) / displayScale;
  // Measured in points, so a small preview shows the grain of the large print.
  size_t grainCell = size_t(std::fmax(1.0f, std::round(displayScale * 0.7f)));

  float values[15];
  SkyLightColors(stops, exposure, values);
  // A block cannot capture an array.
  const float *lights = values;

  dispatch_apply(height, DISPATCH_APPLY_AUTO, ^(size_t row) {
    uint8_t *pixel = pixels + row * bytesPerRow;
    size_t y = top + row;
    for (size_t x = left; x < left + width; x++, pixel += 4) {
      simd_float2 position = simd_make_float2(x + 0.5f, y + 0.5f) / displayScale;
      simd_float3 color = scene(
        position, size, displayScale, time, day, pattern, sun, moon, moonPresence, borderSpread,
        isCapsule ? 1.0f : 0.0f, lights);
      if (exposure > 1.0f) {
        // The scene's own noise shrinks together with its highlights.
        color = skyDither(inStandardRange(color, exposure), position * displayScale);
      }
      float noise = grain > 0.0f ? grain * grainNoise(x, y, grainCell, grainSeed) : 0.0f;
      pixel[0] = byte(encoded(color.x) + noise);
      pixel[1] = byte(encoded(color.y) + noise);
      pixel[2] = byte(encoded(color.z) + noise);
      pixel[3] = 255;
    }
  });
}

simd_float2 SkyLightBorder(
  simd_float2 place,
  simd_float2 size,
  bool hasLitSides,
  float time,
  float day,
  simd_float4 pattern,
  simd_float4 sun,
  simd_float4 moon,
  float moonPresence,
  float borderSpread,
  bool isCapsule
) {
  auto level = hasLitSides ? skyLevel<SkySides> : skyLevel<SkyEdge>;
  float diagonal = simd_length(size) / simd_min(size.x, size.y);

  // How far one sees along `way` until light, or shadow, closes the view. It
  // closes little by little: the first place in the middle between the two would
  // jump whenever the way begins to touch a bend of the border.
  auto view = [&](simd_float2 way, bool endsInLight) {
    float step = 0.04f;
    float distance = 0.0f;
    float openness = 1.0f;
    for (float far = 0.0f; far < diagonal && openness > 0.001f; far += step) {
      float there = level(
        place + way * far, size, time, day, pattern, sun, moon, moonPresence, borderSpread,
        isCapsule ? 1.0f : 0.0f, nullptr, 0);
      openness *= 1.0f - 0.6f * smoothstep(0.3f, 0.7f, endsInLight ? there : 1.0f - there);
      distance += openness * step;
    }
    return distance;
  };

  // From the shadow only the view toward the light reaches the border, and from
  // the light only the one away from it. On the border the two are the same.
  simd_float2 towardLight = simd_normalize((1.0f - moonPresence) * sun.xy + moonPresence * moon.xy);
  return place + towardLight * (view(towardLight, true) - view(-towardLight, false));
}
