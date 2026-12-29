#pragma once

#include <simd/simd.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Draws the scene of `SkyLight.metal` on the CPU, for a widget extension: iOS
/// does not let one use the GPU in the background.
///
/// The arguments are the shader's own. The light fills a rectangle.
///
/// @param pixels Receives 8-bit Display P3 as red, green, blue and an unused byte.
/// @param stops Fifteen values: five Oklab colors, from the shadow to the source.
void SkyLightRender(
  uint8_t *_Nonnull pixels,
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
  const float *_Nonnull stops
);

#ifdef __cplusplus
}
#endif
