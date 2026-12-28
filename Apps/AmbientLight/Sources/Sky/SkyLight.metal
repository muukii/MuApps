#include <metal_stdlib>
using namespace metal;

// Light without a body, drawn in linear light.
//
// A field from 0 (the far shadow) to 1 (the source) covers the display and is
// colored with the sky's five colors. The field is computed once for the sun
// and once for the moon, and the two cross-fade. Neither body is ever drawn.
//
// The light fills either the whole display or a capsule, which SwiftUI clips.
// Below, the pane is that outline.
//
// Coordinates run in units of the pane's shorter side, from its center,
// with y up. Everything stays in `float`: the hash below falls apart in `half`.

// MARK: - Noise

static inline float skyHash(float3 cell) {
  cell = fract(cell * float3(0.1031f, 0.1030f, 0.0973f));
  cell += dot(cell, cell.yzx + 33.33f);
  return fract((cell.x + cell.y) * cell.z);
}

/// Value noise from 0 to 1 with continuous slope and curvature.
static inline float skyNoise(float3 p) {
  float3 cell = floor(p);
  float3 f = p - cell;
  f = f * f * f * (f * (f * 6.0f - 15.0f) + 10.0f);
  float2 o = float2(0.0f, 1.0f);
  return mix(
    mix(mix(skyHash(cell + o.xxx), skyHash(cell + o.yxx), f.x),
        mix(skyHash(cell + o.xyx), skyHash(cell + o.yyx), f.x), f.y),
    mix(mix(skyHash(cell + o.xxy), skyHash(cell + o.yxy), f.x),
        mix(skyHash(cell + o.xyy), skyHash(cell + o.yyy), f.x), f.y),
    f.z);
}

// MARK: - Motion

/// A very slow unevenness, from -0.5 to 0.5.
static inline float skyDrift(float2 p, float seed, float time) {
  return skyNoise(float3(p * 0.7f + seed, time * 0.03f)) - 0.5f;
}

/// The sway: slow waves with quicker, smaller ones on top, like wind in a
/// curtain. Mostly within -1 to 1, and every seed moves by itself.
static inline float skyAir(float2 p, float seed, float time) {
  return (skyNoise(float3(p + seed * 7.3f, time * 0.04f + seed)) * 4.0f
    + skyNoise(float3(p * 1.7f + seed * 3.1f, time * 0.09f + seed)) * 2.0f
    + skyNoise(float3(p * 2.3f - seed, time * 0.20f + seed))
    - 3.5f) / 2.2f;
}

static inline float skyWave(float2 p, float seed, float time) {
  return skyNoise(float3(p + seed * 5.7f, time * 0.05f + seed)) * 2.0f - 1.0f;
}

/// Slides the plane along itself in a sine wave.
///
/// The wave swings around the middle of the display and never travels, so a
/// border stays an S there: a crest passing through would look like a rising
/// ball. Sliding never folds the plane over, so a border stays one border.
static inline float2 skySlide(
  float2 p, float angle, float size, float wavelength, float seed, float time
) {
  float2 e = float2(cos(angle), sin(angle));
  float swing = 0.17f * skyWave(float2(seed * 0.37f), seed, time);
  return p + size * e
    * sin(2.0f * M_PI_F * (dot(p, float2(-e.y, e.x)) / wavelength + swing));
}

/// The distortion: how far the plane has slid at `p`, one direction after another.
static inline float2 skyBend(float2 p, float time) {
  float2 q = skySlide(p, 1.75f, 0.12f, 1.25f, 31.0f, time);
  q = skySlide(q, 0.35f, 0.10f, 1.70f, 32.0f, time);
  q = skySlide(q, 2.60f, 0.03f, 0.95f, 33.0f, time);
  return q - p;
}

/// Ripples over the sway, each lasting two to four seconds.
///
/// They move the plane and not the color, so they show only where the color
/// changes, and the even parts of the light stay still.
static inline float2 skyRipple(float2 p, float time) {
  float2 wide = float2(
    skyNoise(float3(p * 1.9f + 41.0f, time * 0.27f)),
    skyNoise(float3(p * 1.9f + 57.0f, time * 0.27f)));
  float2 fine = float2(
    skyNoise(float3(p * 3.1f + 73.0f, time * 0.48f)),
    skyNoise(float3(p * 3.1f + 89.0f, time * 0.48f)));
  return 0.090f * (wide - 0.5f) + 0.030f * (fine - 0.5f);
}

/// The tide of the light, from -1 to 1: in for four seconds, out for six, like
/// a calm breath. No two breaths are equally deep.
///
/// Ten seconds divide the four hours after which `SkyClock` turns back, so the
/// turn falls between two breaths.
static inline float skyBreath(float time) {
  float phase = fract(time / 10.0f);
  float cycle = phase < 0.4f ? phase / 0.8f : 0.5f + (phase - 0.4f) / 1.2f;
  float depth = mix(0.55f, 1.0f, skyNoise(float3(5.0f, 11.0f, time * 0.06f)));
  return -depth * cos(2.0f * M_PI_F * cycle);
}

/// The flow of a thick liquid, for light coming from the unit vector `u`.
///
/// Broad lobes swell out of the light and draw back over about seven seconds.
/// What lies farther from the light follows later, so each lobe stretches
/// before its tip moves. Every slope stays below 1, so nothing folds over.
static inline float2 skyOoze(float2 p, float2 u, float time) {
  float2 across = float2(-u.y, u.x);
  float late = time - 2.5f * (0.5f - dot(p, u));
  float2 q = float2(1.5f * dot(p, across), 0.5f * dot(p, u));
  q.x += 0.5f * (skyNoise(float3(q * 0.8f + 97.0f, late * 0.09f)) - 0.5f);
  float lobe = skyNoise(float3(q + 101.0f, late * 0.15f)) - 0.5f;
  float bulge = skyNoise(float3(q * 1.8f + 113.0f, late * 0.22f)) - 0.5f;
  float lean = skyNoise(float3(q + 127.0f, late * 0.12f)) - 0.5f;
  return (0.26f * lobe + 0.07f * bulge + 0.018f * skyBreath(late)) * u + 0.16f * lean * across;
}

static inline float2 skyTurn(float2 u, float angle) {
  return float2(u.x * cos(angle) - u.y * sin(angle), u.x * sin(angle) + u.y * cos(angle));
}

// MARK: - Shape

static inline float skyErf(float x) {
  float a = abs(x);
  float t = 1.0f + a * (0.278393f + a * (0.230389f + a * (0.000972f + a * 0.078108f)));
  t *= t;
  return sign(x) * (1.0f - 1.0f / (t * t));
}

/// A step at `d` = 0 blurred with a Gaussian of standard deviation `sigma`.
static inline float skySoftStep(float d, float sigma) {
  return 0.5f + 0.5f * skyErf(d / (sigma * 1.4142f));
}

/// One point of the pane, shared by both fields.
struct SkyPoint {
  float2 p;
  float2 bend;
  /// The quicker, smaller part of the motion.
  float2 stir;
  bool isViscous;
  float2 halfSize;
  bool isCapsule;
  float time;
  /// 1 while only the sun shines, 0 while only the moon does.
  float sunShare;
  float sunHeight;

  /// Position along the unit vector `u`, reaching 1 where the pane ends: at the
  /// corner of a rectangle, or at the round end of a capsule.
  float along(float2 q, float2 u) const {
    float shorter = min(halfSize.x, halfSize.y);
    float span = isCapsule
      ? dot(abs(u), halfSize - shorter) + shorter
      : dot(abs(u), halfSize);
    return dot(q, u) / span;
  }

  /// Distance inward from the outline of the pane.
  float depth() const {
    if (isCapsule) {
      float shorter = min(halfSize.x, halfSize.y);
      float2 core = halfSize - shorter;
      return shorter - length(p - clamp(p, -core, core));
    }
    float2 rim = halfSize - abs(p);
    return min(rim.x, rim.y);
  }
};

/// One border between light and shadow, crossing the whole display.
struct SkyEdge {
  static float field(SkyPoint point, float2 u, float fill) {
    constexpr float softness = 0.20f;
    float2 p = point.p + point.bend + point.stir;
    float s = point.along(p, u);
    float border = (1.0f - 2.0f * fill) * 0.8f
      + 0.07f * skyDrift(p, 0.0f, point.time)
      + 0.16f * skyAir(p * 0.7f, 3.0f, point.time);
    float blur = mix(0.16f, 0.62f, softness) * exp(0.40f * skyAir(p * 0.7f, 4.0f, point.time));
    return mix(0.10f, 0.93f, skySoftStep(s - border, blur)) + 0.07f * s;
  }
};

/// The sides of the pane are the lamps. Each is as bright, and reaches as far,
/// as it faces the light.
struct SkySides {
  static float field(SkyPoint point, float2 u, float fill) {
    constexpr float softness = 0.30f;
    float2 halfSize = point.halfSize;
    // The lamps stay in place at the rim. The stir is small enough to set in
    // right beside it, where the narrow borders of this form are.
    float depth = point.depth();
    float2 p = point.p
      + 0.7f * point.bend * smoothstep(0.0f, 0.5f, depth)
      + point.stir * (point.isViscous
        ? 1.3f * smoothstep(0.0f, 0.34f, depth)
        : 0.6f * smoothstep(0.0f, 0.16f, depth));

    float moonShare = 1.0f - point.sunShare;
    float high = point.sunShare * point.sunHeight;
    float shorter = min(halfSize.x, halfSize.y);
    float s = point.along(p, u);
    float from = mix((1.0f - 2.0f * fill) * 0.9f, 0.2f, point.sunShare);
    float full = smoothstep(0.60f, 1.0f, fill) * moonShare;
    float lengthwise = mix(skySoftStep(s - from + 0.35f, 0.55f), 1.0f, full);

    float shadow = 1.0f;
    if (point.isCapsule) {
      // A capsule has no sides: its whole rim is one lamp, and each stretch of
      // it counts by the way it faces. `e` rounds off the crease in the middle.
      float e = 0.35f * shorter;
      float2 core = halfSize - shorter;
      float2 q = 0.5f * (sqrt((p + core) * (p + core) + e * e) - sqrt((p - core) * (p - core) + e * e));
      float2 v = p - q;
      float l = sqrt(dot(v, v) + e * e);
      float lamp = skySoftStep(dot(v / l, u) - from, 0.42f) / skySoftStep(0.94f - from, 0.42f);
      float inward = max(shorter - (l - e) * shorter / (sqrt(shorter * shorter + e * e) - e), 0.0f);
      float reach = ((0.14f + 0.42f * lamp) * mix(0.55f, 1.15f, fill) + 1.5f * full + 0.8f * high * lamp)
        * mix(0.75f, 1.5f, softness)
        * shorter
        * (1.0f + 0.25f * skyDrift(p, 3.0f, point.time))
        * exp(0.30f * skyAir(p * 0.6f, 9.0f, point.time));
      shadow = 1.0f - 0.95f * min(lamp, 1.05f) * lengthwise
        * exp(-inward * inward / (2.0f * reach * reach));
    } else {
      float brightest = skySoftStep(max(abs(u.x), abs(u.y)) - from, 0.42f);

      // Right, left, top, bottom.
      float4 distances = float4(halfSize.x - p.x, halfSize.x + p.x, halfSize.y - p.y, halfSize.y + p.y);
      float4 facing = float4(u.x, -u.x, u.y, -u.y);
      float4 span = float4(float2(halfSize.x), float2(mix(shorter, halfSize.y, 0.6f)));

      for (int i = 0; i < 4; i++) {
        float lamp = skySoftStep(facing[i] - from, 0.42f) / brightest;
        float reach = ((0.14f + 0.42f * lamp) * mix(0.55f, 1.15f, fill) + 0.75f * full + 0.8f * high * lamp)
          * mix(0.75f, 1.5f, softness)
          * span[i]
          * (1.0f + 0.25f * skyDrift(p, float(i) * 7.0f, point.time))
          * exp(0.30f * skyAir(p * 0.6f, float(i) + 9.0f, point.time));
        shadow *= 1.0f - 0.95f * lamp * lengthwise
          * exp(-distances[i] * distances[i] / (2.0f * reach * reach));
      }
    }
    return 0.08f + 0.85f * (1.0f - shadow) + 0.06f * s + 0.18f * high;
  }
};

// MARK: - Color

static inline float3 skyLinearSRGB(float3 oklab) {
  float3 lms = float3(
    oklab.x + 0.3963377774f * oklab.y + 0.2158037573f * oklab.z,
    oklab.x - 0.1055613458f * oklab.y - 0.0638541728f * oklab.z,
    oklab.x - 0.0894841775f * oklab.y - 1.2914855480f * oklab.z);
  lms = lms * lms * lms;
  return max(float3(
    4.0767416621f * lms.x - 3.3077115913f * lms.y + 0.2309699292f * lms.z,
    -1.2684380046f * lms.x + 2.6097574011f * lms.y - 0.3413193965f * lms.z,
    -0.0041960863f * lms.x - 0.7034186147f * lms.y + 1.7076147010f * lms.z), 0.0f);
}

/// The sky's color at `t`, where neighboring stops overlap as wide Gaussians.
static inline float3 skyRamp(device const float *stops, float t) {
  float3 sum = float3(0.0f);
  float total = 0.0f;
  for (int i = 0; i < 5; i++) {
    float d = saturate(t) * 4.0f - float(i);
    float weight = exp(-d * d * 1.1f);
    sum += weight * float3(stops[i * 3], stops[i * 3 + 1], stops[i * 3 + 2]);
    total += weight;
  }
  return sum / total;
}

/// Rounds off what exceeds the display's white instead of clipping it.
static inline float3 skyRollOff(float3 color) {
  float peak = max3(color.r, color.g, color.b);
  if (peak <= 0.8f) {
    return color;
  }
  float limited = 0.8f + 0.2f * (1.0f - exp(-(peak - 0.8f) / 0.2f));
  return mix(color * limited / peak, float3(limited), 0.35f * smoothstep(1.0f, 2.5f, peak));
}

/// Noise worth one step of 8-bit sRGB, which breaks up banding.
///
/// The step is converted to linear light through the slope of the sRGB curve.
/// The same noise added in linear light would be up to 13 steps tall near
/// black, and would make the dark side glow.
static inline float3 skyDither(float3 color, float2 pixel) {
  float noise = fract(52.9829189f * fract(dot(pixel, float2(0.06711056f, 0.00583715f)))) - 0.5f;
  float3 slope = select(2.2749f * pow(color, 7.0f / 12.0f), float3(1.0f / 12.92f), color <= 0.0031308f);
  float3 isLit = step(1.5f / 255.0f / 12.92f, color);
  return color + noise / 255.0f * slope * isLit;
}

// MARK: - Scene

/// `sun` holds the direction (right, up), the fill and the height; `moon` holds
/// the direction, the fill and the fullness. `size` is the size of the pane, and
/// `isCapsule` is 1 when it is a capsule. `stops` holds five Oklab colors,
/// darkest first.
///
/// `exposure` multiplies the brightest light. `motion` is 1 for the flow of a
/// thick liquid and 0 for the ripples and the breath.
template <typename Form>
static half4 skyScene(
  float2 position,
  float2 size,
  float displayScale,
  float time,
  float4 sun,
  float4 moon,
  float moonPresence,
  float isCapsule,
  device const float *stops,
  float exposure,
  float motion
) {
  float shorterSide = min(size.x, size.y);
  float2 p = float2(position.x - 0.5f * size.x, 0.5f * size.y - position.y) / shorterSide;

  SkyPoint point;
  point.p = p;
  point.bend = skyBend(p, time);
  point.halfSize = 0.5f * size / shorterSide;
  point.isCapsule = isCapsule > 0.5f;
  point.time = time;
  point.sunShare = 1.0f - moonPresence;
  point.sunHeight = sun.w;

  // The light's direction itself sways a little.
  float sway = 0.08f * skyAir(float2(0.37f, 0.71f), 1.0f, time);

  // Looking a little closer to the light lets the light come a little closer.
  point.isViscous = motion > 0.5f;
  float breath = point.isViscous ? 0.0f : 0.022f * skyBreath(time);
  float2 ripple = point.isViscous ? float2(0.0f) : skyRipple(p, time);

  float t = 0.0f;
  if (moonPresence < 1.0f) {
    float2 u = skyTurn(sun.xy, sway);
    point.stir = point.isViscous ? skyOoze(p, u, time) : ripple + breath * u;
    t += (1.0f - moonPresence) * Form::field(point, u, sun.z);
  }
  if (moonPresence > 0.0f) {
    // A full moon has no dark side: light fills the display and only a faint
    // sway is left.
    float whole = 0.97f + 0.05f * skyAir(p * 0.7f, 4.0f, time) + 0.04f * p.y;
    float2 u = skyTurn(moon.xy, sway);
    point.stir = point.isViscous ? skyOoze(p, u, time) : ripple + breath * u;
    t += moonPresence * mix(Form::field(point, u, moon.z), whole, moon.w);
  }

  // Each border between two colors bends by its own amount, so the bands pull
  // apart and close up.
  t += 1.3f * t * t * (1.0f - t) * (1.0f - t) * skyWave(p * 1.2f, 25.0f, time);

  float3 color = skyLinearSRGB(skyRamp(stops, t + 0.05f * skyDrift(p, 9.0f, time)));
  color = skyRollOff(color);
  // The boost grows with the light, so the shadow keeps its depth beside it.
  float glow = smoothstep(0.25f, 1.0f, max3(color.r, color.g, color.b));
  color *= mix(1.0f, exposure, glow);
  color = skyDither(color, position * displayScale);
  return half4(half3(color), 1.0h);
}

// `headroomTag` is never read. SwiftUI renders in EDR because it receives it.

[[ stitchable ]] half4 skyLightEdge(
  float2 position,
  half4 currentColor,
  float2 size,
  float displayScale,
  float time,
  float4 sun,
  float4 moon,
  float moonPresence,
  float isCapsule,
  device const float *stops,
  int stopValueCount,
  float exposure,
  half4 headroomTag,
  float motion
) {
  return skyScene<SkyEdge>(
    position, size, displayScale, time, sun, moon, moonPresence, isCapsule, stops, exposure, motion);
}

[[ stitchable ]] half4 skyLightSides(
  float2 position,
  half4 currentColor,
  float2 size,
  float displayScale,
  float time,
  float4 sun,
  float4 moon,
  float moonPresence,
  float isCapsule,
  device const float *stops,
  int stopValueCount,
  float exposure,
  half4 headroomTag,
  float motion
) {
  return skyScene<SkySides>(
    position, size, displayScale, time, sun, moon, moonPresence, isCapsule, stops, exposure, motion);
}
