#include "SkyLightRenderer.h"

#include <cmath>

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

/// From linear light to 8 bits, on the curve that Display P3 shares with sRGB.
inline uint8_t encoded(float linear) {
  float x = saturate(linear);
  float value = x <= 0.0031308f ? 12.92f * x : 1.055f * std::pow(x, 1.0f / 2.4f) - 0.055f;
  return uint8_t(value * 255.0f + 0.5f);
}

}  // namespace

void SkyLightRender(
  uint8_t *pixels,
  size_t width,
  size_t height,
  size_t bytesPerRow,
  float displayScale,
  bool hasLitSides,
  float time,
  float day,
  simd_float4 pattern,
  simd_float4 sun,
  simd_float4 moon,
  float moonPresence,
  float borderSpread,
  const float *stops
) {
  auto scene = hasLitSides ? skyScene<SkySides> : skyScene<SkyEdge>;
  simd_float2 size = simd_make_float2(width, height) / displayScale;

  for (size_t y = 0; y < height; y++) {
    uint8_t *pixel = pixels + y * bytesPerRow;
    for (size_t x = 0; x < width; x++, pixel += 4) {
      simd_float2 position = simd_make_float2(x + 0.5f, y + 0.5f) / displayScale;
      simd_float3 color = scene(
        position, size, displayScale, time, day, pattern, sun, moon, moonPresence, borderSpread,
        0.0f, stops, 1.0f);
      pixel[0] = encoded(color.x);
      pixel[1] = encoded(color.y);
      pixel[2] = encoded(color.z);
      pixel[3] = 255;
    }
  }
}
