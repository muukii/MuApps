#include "light.h"
// The scene is private to this file.
#include "../../../ios/Sources/Sky/SkyLightRenderer.cpp"

void ReferenceRender(
  uint8_t *pixels, size_t width, size_t height, float displayScale, bool hasLitSides,
  bool isCapsule, float time, float day, simd_float4 pattern, simd_float4 sun, simd_float4 moon,
  float moonPresence, float borderSpread, const float *stops
) {
  auto scene = hasLitSides ? skyScene<SkySides> : skyScene<SkyEdge>;
  simd_float2 size = simd_make_float2(width, height) / displayScale;
  float lights[15];
  SkyLightColors(stops, 1.0f, lights);
  for (size_t y = 0; y < height; y++) {
    for (size_t x = 0; x < width; x++, pixels += 3) {
      simd_float3 color = scene(
        simd_make_float2(x + 0.5f, y + 0.5f) / displayScale, size, displayScale, time, day, pattern,
        sun, moon, moonPresence, borderSpread, isCapsule ? 1.0f : 0.0f, lights);
      for (int i = 0; i < 3; i++) pixels[i] = byte(encoded(color[i]));
    }
  }
}
