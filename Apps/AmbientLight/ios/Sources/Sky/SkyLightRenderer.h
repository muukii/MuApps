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
/// The arguments are the shader's own.
///
/// @param pixels Receives 8-bit Display P3 as red, green, blue and an unused byte.
/// @param width The pixels to draw, which may be a part of the light.
/// @param wholeWidth The pixels of the whole light.
/// @param left Where the drawn part begins in the whole light, in pixels.
/// @param isCapsule Whether the light is that of a capsule. All pixels are drawn
///   either way, so the caller cuts out the capsule.
/// @param stops Fifteen values: five Oklab colors, from the shadow to the source.
/// @param exposure Above 1, the light is drawn as an HDR display shows it and then
///   brought back into standard range.
/// @param grain The strength of a print's grain, where 0 is none.
/// @param grainSeed Pictures with different seeds have different grains.
void SkyLightRender(
  uint8_t *_Nonnull pixels,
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
  const float *_Nonnull stops,
  float exposure,
  float grain,
  uint32_t grainSeed
);

/// Turns the palette's colors into the lights that the shader blends. They are the
/// same for every pixel.
///
/// @param stops Fifteen values: five Oklab colors, from the shadow to the source.
/// @param exposure How many times the brightest light is raised.
/// @param lights Receives fifteen values in linear Display P3.
void SkyLightColors(const float *_Nonnull stops, float exposure, float *_Nonnull lights);

/// Finds the border between light and shadow that a finger at `place` reaches
/// for: straight toward the light from the shadow, and straight away from it from
/// the light. While the finger and the border move smoothly, the result does too.
///
/// Places run in units of the light's shorter side, from its center, with y up.
/// The other arguments are the shader's own.
///
/// @return A place far out when there is no border that way.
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
);

#ifdef __cplusplus
}
#endif
