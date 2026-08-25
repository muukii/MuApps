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

static float inputColorDecodePiecewiseLog10(
  float encoded,
  float4 parameters0,
  float4 parameters1
) {
  const bool usesLinearAtCut = parameters1.w < 0.5;
  if (
    encoded < parameters0.x
    || (encoded == parameters0.x && usesLinearAtCut)
  ) {
    return (encoded - parameters1.z) / parameters1.y;
  }
  return (
    pow(10.0, (encoded - parameters1.x) / parameters0.w)
      - parameters0.z
  ) / parameters0.y;
}

static float inputColorDecodePiecewiseNaturalLog(
  float encoded,
  float4 parameters0,
  float4 parameters1
) {
  const bool usesLinearAtCut = parameters1.w < 0.5;
  if (
    encoded < parameters0.x
    || (encoded == parameters0.x && usesLinearAtCut)
  ) {
    return (encoded - parameters1.z) / parameters1.y;
  }
  return (
    exp((encoded - parameters1.x) / parameters0.w) - parameters0.z
  ) / parameters0.y;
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

static float inputColorDecodeARRILogC4(float encoded) {
  const float a = (pow(2.0, 18.0) - 16.0) / 117.45;
  const float b = (1023.0 - 95.0) / 1023.0;
  const float c = 95.0 / 1023.0;
  const float s = (
    7.0 * log(2.0) * pow(2.0, 7.0 - 14.0 * c / b)
  ) / (a * b);
  const float t = (
    pow(2.0, 14.0 * (-c / b) + 6.0) - 64.0
  ) / a;
  if (encoded < 0.0) {
    return encoded * s + t;
  }
  return (
    pow(2.0, 14.0 * (encoded - c) / b + 6.0) - 64.0
  ) / a;
}

static float inputColorDecodeCanonSignedLog(
  float encoded,
  float4 parameters0
) {
  const float slope = parameters0.x;
  const float multiplier = parameters0.y;
  const float offset = parameters0.z;
  float canonLinear;
  if (encoded < offset) {
    canonLinear = -(
      pow(10.0, (offset - encoded) / slope) - 1.0
    ) / multiplier;
  } else {
    canonLinear = (
      pow(10.0, (encoded - offset) / slope) - 1.0
    ) / multiplier;
  }
  return canonLinear * 0.9;
}

static float inputColorDecodeCanonLog3(float encoded) {
  float canonLinear;
  if (encoded < 0.097465473) {
    canonLinear = (
      1.0 - pow(10.0, (0.12783901 - encoded) / 0.36726845)
    ) / 14.98325;
  } else if (encoded <= 0.15277891) {
    canonLinear = (encoded - 0.12512219) / 1.9754798;
  } else {
    canonLinear = (
      pow(10.0, (encoded - 0.12240537) / 0.36726845) - 1.0
    ) / 14.98325;
  }
  return canonLinear * 0.9;
}

static float inputColorDecodeNikonNLog(float encoded) {
  const float codeValue = encoded * 1023.0;
  if (codeValue < 452.0) {
    const float base = codeValue / 650.0;
    return base * base * base - 0.0075;
  }
  return exp((codeValue - 619.0) / 150.0);
}

static float inputColorDecodeGoProGPLog2(float encoded) {
  const float sensorLinear = (pow(600.0, encoded) - 1.0) / 599.0;
  return sensorLinear * pow(2.0, 1.8);
}

static float inputColorDecodeCameraLog(
  float encoded,
  float transfer,
  float4 parameters0,
  float4 parameters1
) {
  if (transfer < 1.5) {
    return inputColorDecodePiecewiseLog10(
      encoded,
      parameters0,
      parameters1
    );
  }
  if (transfer < 2.5) {
    return inputColorDecodePiecewiseNaturalLog(
      encoded,
      parameters0,
      parameters1
    );
  }
  if (transfer < 3.5) {
    return inputColorDecodeAppleLog(encoded);
  }
  if (transfer < 4.5) {
    return inputColorDecodeARRILogC4(encoded);
  }
  if (transfer < 5.5) {
    return inputColorDecodeCanonSignedLog(encoded, parameters0);
  }
  if (transfer < 6.5) {
    return inputColorDecodeCanonLog3(encoded);
  }
  if (transfer < 7.5) {
    return inputColorDecodeNikonNLog(encoded);
  }
  return inputColorDecodeGoProGPLog2(encoded);
}

static float inputColorEncodeDaVinciIntermediate(float linear) {
  if (linear > 0.00262409) {
    return (log2(linear + 0.0075) + 7.0) * 0.07329248;
  }
  return linear * 10.44426855;
}

extern "C" { namespace coreimage {

  /// Decodes camera Log values and converts source primaries to linear P3.
  [[ stitchable ]] float4 cameraLogDecode(
    sample_t source,
    float transfer,
    float4 parameters0,
    float4 parameters1,
    float3 matrixRow0,
    float3 matrixRow1,
    float3 matrixRow2
  ) {
    const float3 linear = float3(
      inputColorDecodeCameraLog(
        source.r,
        transfer,
        parameters0,
        parameters1
      ),
      inputColorDecodeCameraLog(
        source.g,
        transfer,
        parameters0,
        parameters1
      ),
      inputColorDecodeCameraLog(
        source.b,
        transfer,
        parameters0,
        parameters1
      )
    );
    const float3 linearDisplayP3 = inputColorMultiplyRows(
      matrixRow0,
      matrixRow1,
      matrixRow2,
      linear
    );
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
