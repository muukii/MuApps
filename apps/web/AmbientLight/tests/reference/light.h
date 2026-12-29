#pragma once

#include "../../../../ios/AmbientLight/Sources/Sky/SkyLightRenderer.h"

/// `SkyLightRender` with the choice of the capsule, which the widget does not need.
#ifdef __cplusplus
extern "C"
#endif
void ReferenceRender(
  uint8_t *_Nonnull pixels, size_t width, size_t height, float displayScale, bool hasLitSides,
  bool isCapsule, float time, float day, simd_float4 pattern, simd_float4 sun, simd_float4 moon,
  float moonPresence, float borderSpread, const float *_Nonnull stops
);
