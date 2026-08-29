//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

// Scene-linear YRGB Tone Curve for Färg.
//
// The first half of curveTable stores normalized Y/Red outputs in RG; the
// second half stores Green/Blue. The table includes tangent extensions from
// moved endpoints through normalized Input 0...1. Inputs beyond that domain
// continue from the table boundary with the same endpoint tangent.

#include <CoreImage/CoreImage.h>
using namespace metal;

static float toneCurveLinearToNormalized(float linear) {
  constexpr float shift = -0.000157849851665374;
  constexpr float linearBreak = 0.0041318374739483946;
  constexpr float linearToeGain = 363.034608563;

  float stop;
  if (linear < linearBreak) {
    stop = linear * linearToeGain - 7.0;
  } else {
    stop = log2((linear + shift) / (0.18 + shift));
  }
  return (stop + 7.0) / 14.0;
}

static float toneCurveNormalizedToLinear(float normalized) {
  constexpr float shift = -0.000157849851665374;
  constexpr float linearToeGain = 363.034608563;

  const float stop = normalized * 14.0 - 7.0;
  if (stop < -5.5) {
    return (stop + 7.0) / linearToeGain;
  }
  return exp2(stop) * (0.18 + shift) - shift;
}

static float toneCurveNormalizedOutput(
  coreimage::sampler curveTable,
  float normalizedInput,
  float tableBase,
  float tableComponent,
  float lowerOutput,
  float upperOutput,
  float lowerTangent,
  float upperTangent
) {
  if (normalizedInput < 0.0) {
    return lowerOutput + lowerTangent * normalizedInput;
  }
  if (normalizedInput > 1.0) {
    return upperOutput + upperTangent * (normalizedInput - 1.0);
  }

  const float x = tableBase + 0.5 + normalizedInput * 4095.0;
  const float2 sampled = curveTable.sample(
    curveTable.transform(float2(x, 0.5))
  ).rg;
  return mix(sampled.x, sampled.y, tableComponent);
}

static float toneCurveApply(
  float linear,
  coreimage::sampler curveTable,
  float tableBase,
  float tableComponent,
  float lowerOutput,
  float upperOutput,
  float lowerTangent,
  float upperTangent
) {
  const float normalizedInput = toneCurveLinearToNormalized(linear);
  const float normalizedOutput = toneCurveNormalizedOutput(
    curveTable,
    normalizedInput,
    tableBase,
    tableComponent,
    lowerOutput,
    upperOutput,
    lowerTangent,
    upperTangent
  );
  return toneCurveNormalizedToLinear(normalizedOutput);
}

extern "C" { namespace coreimage {

  /// Applies Red/Green/Blue curves followed by true Display-P3 luminance Y.
  float4 fargToneCurve(
    sampler inputImage,
    sampler curveTable,
    float4 lowerOutputs,
    float4 upperOutputs,
    float4 lowerTangents,
    float4 upperTangents,
    float4 activeChannels
  ) {
    const float4 source = inputImage.sample(inputImage.coord());
    if (source.a <= 0.0) {
      return source;
    }

    float4 straight = unpremultiply(source);
    if (activeChannels.y > 0.5) {
      straight.r = toneCurveApply(
        straight.r,
        curveTable,
        0.0,
        1.0,
        lowerOutputs.y,
        upperOutputs.y,
        lowerTangents.y,
        upperTangents.y
      );
    }
    if (activeChannels.z > 0.5) {
      straight.g = toneCurveApply(
        straight.g,
        curveTable,
        4096.0,
        0.0,
        lowerOutputs.z,
        upperOutputs.z,
        lowerTangents.z,
        upperTangents.z
      );
    }
    if (activeChannels.w > 0.5) {
      straight.b = toneCurveApply(
        straight.b,
        curveTable,
        4096.0,
        1.0,
        lowerOutputs.w,
        upperOutputs.w,
        lowerTangents.w,
        upperTangents.w
      );
    }

    if (activeChannels.x > 0.5) {
      constexpr float3 displayP3Luminance = float3(
        0.2289745641,
        0.6917385218,
        0.0792869141
      );
      const float inputY = dot(straight.rgb, displayP3Luminance);
      const float outputY = toneCurveApply(
        inputY,
        curveTable,
        0.0,
        0.0,
        lowerOutputs.x,
        upperOutputs.x,
        lowerTangents.x,
        upperTangents.x
      );
      straight.rgb += outputY - inputY;
    }

    return premultiply(straight);
  }

}}
