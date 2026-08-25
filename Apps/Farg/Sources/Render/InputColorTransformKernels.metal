//
// Copyright (c) 2026 Hiroshi Kimura(Muukii) <muukii.app@gmail.com>
//

// Analytic input color transforms for Färg.
//
// Every constant comes from the camera manufacturer's published Log profile or
// Blackmagic Design's DaVinci Wide Gamut / Intermediate specification. The
// source CIImage is deliberately unmanaged so these kernels receive unmodified
// RGB code values rather than Core Image's prior interpretation of metadata.

#include <CoreImage/CoreImage.h>
using namespace metal;

static float3 inputColorMultiplyRows(
  float3 row0,
  float3 row1,
  float3 row2,
  float3 value
) {
  return float3(
    dot(row0, value),
    dot(row1, value),
    dot(row2, value)
  );
}

static float inputColorDecodeLeicaLLog(float encoded) {
  if (encoded <= 0.138) {
    return (encoded - 0.09) / 8.0;
  }
  return (pow(10.0, (encoded - 0.6) / 0.27) - 0.0115) / 1.3;
}

static float inputColorDecodeInsta360ILog10Bit(float encoded) {
  if (encoded < 0.154402) {
    return (encoded - 0.09055934) / 5.77837328;
  }
  return pow(10.0, (encoded - 0.623992) / 0.280055) - 0.01;
}

static float inputColorDecodeAppleLog(float encoded) {
  constexpr float linearFloor = -0.05641088;
  constexpr float transition = 0.20855531595464202;
  if (encoded < 0.0) {
    return linearFloor;
  }
  if (encoded < transition) {
    return sqrt(encoded / 47.28711236) + linearFloor;
  }
  return exp2((encoded - 0.69336945) / 0.08550479) - 0.00964052;
}

static float inputColorEncodeDaVinciIntermediate(float linear) {
  if (linear > 0.00262409) {
    return (log2(linear + 0.0075) + 7.0) * 0.07329248;
  }
  return linear * 10.44426855;
}

extern "C" { namespace coreimage {

  /// Decodes camera Log code values and converts source primaries to linear P3.
  ///
  /// profile: 1 Leica L-Log BT.2020, 2 Insta360 10-bit I-Log BT.2020,
  /// 3 Apple Log BT.2020, 4 Apple Log 2 Apple Wide Gamut.
  [[ stitchable ]] float4 cameraLogDecode(sample_t source, float profile) {
    float3 linear;
    if (profile < 1.5) {
      linear = float3(
        inputColorDecodeLeicaLLog(source.r),
        inputColorDecodeLeicaLLog(source.g),
        inputColorDecodeLeicaLLog(source.b)
      );
    } else if (profile < 2.5) {
      linear = float3(
        inputColorDecodeInsta360ILog10Bit(source.r),
        inputColorDecodeInsta360ILog10Bit(source.g),
        inputColorDecodeInsta360ILog10Bit(source.b)
      );
    } else {
      linear = float3(
        inputColorDecodeAppleLog(source.r),
        inputColorDecodeAppleLog(source.g),
        inputColorDecodeAppleLog(source.b)
      );
    }

    float3 linearDisplayP3;
    if (profile < 3.5) {
      linearDisplayP3 = inputColorMultiplyRows(
        float3(1.343578252584, -0.282179670526, -0.061398582058),
        float3(-0.065297452789, 1.075787915849, -0.010490463059),
        float3(0.002821787262, -0.019598494524, 1.016776707263),
        linear
      );
    } else {
      linearDisplayP3 = inputColorMultiplyRows(
        float3(1.381979018403, -0.193471576976, -0.188507441428),
        float3(-0.064189310208, 1.253794751070, -0.189605440861),
        float3(-0.019606442775, -0.087792531131, 1.107398973906),
        linear
      );
    }
    return float4(linearDisplayP3, source.a);
  }

  /// Converts Färg's linear Display-P3 working values to numeric DWG/DI values.
  [[ stitchable ]] float4 davinciIntermediateEncode(sample_t source) {
    float3 linearDWG = inputColorMultiplyRows(
      float3(0.673517239497, 0.201591525565, 0.124891234418),
      float3(0.060329060102, 0.750034218489, 0.189636728136),
      float3(0.056543796577, 0.127074171749, 0.816382029064),
      source.rgb
    );
    float3 encoded = float3(
      inputColorEncodeDaVinciIntermediate(linearDWG.r),
      inputColorEncodeDaVinciIntermediate(linearDWG.g),
      inputColorEncodeDaVinciIntermediate(linearDWG.b)
    );
    return float4(encoded, source.a);
  }

}}
