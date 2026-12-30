// `SkyLightRenderer.cpp` includes this file too, and runs the scene on the CPU.
#ifdef __METAL_VERSION__
#include <SwiftUI/SwiftUI_Metal.h>
#include <metal_stdlib>
using namespace metal;
#endif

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
// with y up. Everything stays in `float`: in `half`, the time of the motion would
// skip whole seconds.

// MARK: - Noise

/// The seconds the motion has run, and the pattern of the day that it plays.
/// `SkyPattern` tells more about the last three.
struct SkyMotion {
  float time;
  uint day;
  float3 bends;
  float strength;
};

/// An even value from 0 to 1 for each corner of the noise, on each day.
///
/// It uses whole numbers, which the CPU and the GPU calculate alike. They round
/// fractions differently, and a hash makes so much of that difference that the
/// widget would show another light than the app.
static inline float skyHash(int x, int y, int z, uint day) {
  uint h = (uint(x) * 0x9E3779B1u + uint(y) * 0x85EBCA77u + uint(z) * 0xC2B2AE3Du)
    ^ (day * 0x27D4EB2Fu);
  h = (h ^ (h >> 16)) * 0x21F0AAADu;
  h = (h ^ (h >> 15)) * 0xD35A2D97u;
  h ^= h >> 15;
  // A float holds 24 bits exactly.
  return float(h >> 8) / 16777216.0f;
}

/// Value noise from 0 to 1 with continuous slope and curvature. Every day has
/// its own, which rests in the middle while its strength is 0.
static inline float skyNoise(float3 p, SkyMotion motion) {
  float3 cell = floor(p);
  float3 f = p - cell;
  f = f * f * f * (f * (f * 6.0f - 15.0f) + 10.0f);
  int x = int(cell.x);
  int y = int(cell.y);
  int z = int(cell.z);
  uint d = motion.day;
  float noise = mix(
    mix(mix(skyHash(x, y, z, d), skyHash(x + 1, y, z, d), f.x),
        mix(skyHash(x, y + 1, z, d), skyHash(x + 1, y + 1, z, d), f.x), f.y),
    mix(mix(skyHash(x, y, z + 1, d), skyHash(x + 1, y, z + 1, d), f.x),
        mix(skyHash(x, y + 1, z + 1, d), skyHash(x + 1, y + 1, z + 1, d), f.x), f.y),
    f.z);
  return mix(0.5f, noise, motion.strength);
}

// MARK: - Motion

/// A very slow unevenness, from -0.5 to 0.5.
static inline float skyDrift(float2 p, float seed, SkyMotion motion) {
  return skyNoise(float3(p * 0.7f + seed, motion.time * 0.03f), motion) - 0.5f;
}

/// The sway: slow waves with quicker, smaller ones on top, like wind in a
/// curtain. Mostly within -1 to 1, and every seed moves by itself.
static inline float skyAir(float2 p, float seed, SkyMotion motion) {
  return (skyNoise(float3(p + seed * 7.3f, motion.time * 0.04f + seed), motion) * 4.0f
    + skyNoise(float3(p * 1.7f + seed * 3.1f, motion.time * 0.09f + seed), motion) * 2.0f
    + skyNoise(float3(p * 2.3f - seed, motion.time * 0.20f + seed), motion)
    - 3.5f) / 2.2f;
}

static inline float skyWave(float2 p, float seed, SkyMotion motion) {
  return skyNoise(float3(p + seed * 5.7f, motion.time * 0.05f + seed), motion) * 2.0f - 1.0f;
}

/// Slides the plane along itself in a sine wave.
///
/// The wave swings around the middle of the display and never travels, so a
/// border stays an S there: a crest passing through would look like a rising
/// ball. Sliding never folds the plane over, so a border stays one border.
static inline float2 skySlide(
  float2 p, float angle, float size, float wavelength, float seed, SkyMotion motion
) {
  float2 e = float2(cos(angle), sin(angle));
  float swing = 0.17f * skyWave(float2(seed * 0.37f), seed, motion);
  return p + size * e
    * sin(2.0f * M_PI_F * (dot(p, float2(-e.y, e.x)) / wavelength + swing));
}

/// The distortion: how far the plane has slid at `p`, one direction after another.
///
/// Each day bends them to its own sides, some more and some less.
static inline float2 skyBend(float2 p, SkyMotion motion) {
  float3 size = float3(0.12f, 0.10f, 0.03f) * motion.bends * motion.strength;
  float2 q = skySlide(p, 1.75f, size.x, 1.25f, 31.0f, motion);
  q = skySlide(q, 0.35f, size.y, 1.70f, 32.0f, motion);
  q = skySlide(q, 2.60f, size.z, 0.95f, 33.0f, motion);
  return q - p;
}

/// The tide of the light, from -1 to 1: in for four seconds, out for six, like
/// a calm breath. No two breaths are equally deep.
///
/// Ten seconds divide the four hours after which `SkyClock` turns back, so the
/// turn falls between two breaths.
static inline float skyBreath(SkyMotion motion) {
  float phase = fract(motion.time / 10.0f);
  float cycle = phase < 0.4f ? phase / 0.8f : 0.5f + (phase - 0.4f) / 1.2f;
  float depth = mix(0.55f, 1.0f, skyNoise(float3(5.0f, 11.0f, motion.time * 0.06f), motion));
  return -depth * cos(2.0f * M_PI_F * cycle);
}

/// The flow of a thick liquid, for light coming from the unit vector `u`.
///
/// Broad lobes swell out of the light and draw back over about seven seconds.
/// What lies farther from the light follows later, so each lobe stretches
/// before its tip moves. Every slope stays below 1, so nothing folds over.
static inline float2 skyOoze(float2 p, float2 u, SkyMotion motion) {
  float2 across = float2(-u.y, u.x);
  SkyMotion late = motion;
  late.time -= 2.5f * (0.5f - dot(p, u));
  float2 q = float2(1.5f * dot(p, across), 0.5f * dot(p, u));
  q.x += 0.5f * (skyNoise(float3(q * 0.8f + 97.0f, late.time * 0.09f), late) - 0.5f);
  float lobe = skyNoise(float3(q + 101.0f, late.time * 0.15f), late) - 0.5f;
  float bulge = skyNoise(float3(q * 1.8f + 113.0f, late.time * 0.22f), late) - 0.5f;
  float lean = skyNoise(float3(q + 127.0f, late.time * 0.12f), late) - 0.5f;
  return (0.26f * lobe + 0.07f * bulge + 0.018f * skyBreath(late)) * u + 0.16f * lean * across;
}

static inline float2 skyTurn(float2 u, float angle) {
  return float2(u.x * cos(angle) - u.y * sin(angle), u.x * sin(angle) + u.y * cos(angle));
}

// MARK: - Pull

/// How far fingers have pulled the light that is now at `p`.
///
/// Light and shadow are like two liquids that do not mix. What a finger pulls out of
/// one of them is a round head, and the light around it comes along like a skirt.
///
/// Each pull takes five of the values: a place on the border, the way its light has
/// come from there, and how far to the left of that way the light behind the head
/// trails it. Between two fingers the light follows the one that moves it farther. Added
/// up, two pulls would carry the border past both.
static inline float2 skyPull(float2 p, device const float *pulls, int valueCount) {
  float2 sum = float2(0.0f);
  float total = 0.0f;
  for (int i = 0; i < valueCount; i += 5) {
    float2 way = float2(pulls[i + 2], pulls[i + 3]);
    float2 q = p - float2(pulls[i], pulls[i + 1]) - way;
    float distance = length(way) + 1e-6f;
    float across = dot(q, float2(-way.y, way.x)) / distance;
    float ahead = dot(q, way) / distance;

    // 0 at the head, and about 1 where the border has come from.
    float back = max(-ahead, 0.0f) / (distance + 0.10f);
    across -= pulls[i + 4] * smoothstep(0.0f, 1.2f, back);
    float x = across / (0.34f + 0.30f * smoothstep(0.6f, 1.9f, back));
    float head = exp(-x * x * (0.7f + 0.3f * x * x));
    // A head alone would look pinched.
    float skirt = 1.0f / (1.0f + across * across / 0.49f);
    ahead /= ahead < 0.0f ? 1.1f + 0.7f * distance : 0.6f + 0.3f * distance;

    // Slightly past the way, so that the head has the full color of its liquid.
    float2 pull = 1.1f * way / (1.0f + ahead * ahead) * mix(head, skirt, 0.5f);
    float weight = length(pull);
    sum += weight * pull;
    total += weight;
  }
  return total > 0.0f ? sum / total : sum;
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
  /// The flow over the sway, the quicker part of the motion.
  float2 stir;
  float2 halfSize;
  bool isCapsule;
  SkyMotion motion;
  /// 1 while only the sun shines, 0 while only the moon does.
  float sunShare;
  float sunHeight;
  /// 1 while the border of an evening is widest.
  float borderSpread;
  /// Near 1 where the light has been pulled far. The border is sharper there, so that
  /// the two sides do not seem to mix.
  float pulled;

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
      + 0.07f * skyDrift(p, 0.0f, point.motion)
      + 0.16f * skyAir(p * 0.7f, 3.0f, point.motion)
      - 0.10f * point.borderSpread;
    float blur = mix(0.16f, 0.62f, softness)
      * exp(0.40f * skyAir(p * 0.7f, 4.0f, point.motion))
      * (1.0f + 0.60f * point.borderSpread)
      * (1.0f - 0.35f * point.pulled);
    // A steady slope takes over part of the step, so no color fills the whole of
    // either side.
    float lit = 0.93f - 0.10f * point.borderSpread;
    float slope = 0.07f + 0.10f * point.borderSpread;
    return mix(0.10f, lit, skySoftStep(s - border, blur)) + slope * s;
  }
};

/// The sides of the pane are the lamps. Each is as bright, and reaches as far,
/// as it faces the light.
struct SkySides {
  static float field(SkyPoint point, float2 u, float fill) {
    constexpr float softness = 0.30f;
    float2 halfSize = point.halfSize;
    // The lamps stay in place at the rim. The flow sets in closer to it than the
    // bend, since the narrow borders of this form are there.
    float depth = point.depth();
    float2 p = point.p
      + 0.7f * point.bend * smoothstep(0.0f, 0.5f, depth)
      + 1.3f * point.stir * smoothstep(0.0f, 0.34f, depth);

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
        * (1.0f + 0.25f * skyDrift(p, 3.0f, point.motion))
        * exp(0.30f * skyAir(p * 0.6f, 9.0f, point.motion))
        * (1.0f - 0.18f * point.pulled);
      shadow = 1.0f - 0.95f * min(lamp, 1.05f) * lengthwise
        * exp(-inward * inward / (2.0f * reach * reach));
    } else {
      float brightest = skySoftStep(max(abs(u.x), abs(u.y)) - from, 0.42f);

      // Right, left, top, bottom. Light pulled in from beyond a lamp is the lamp's own.
      float4 distances = max(
        float4(halfSize.x - p.x, halfSize.x + p.x, halfSize.y - p.y, halfSize.y + p.y), 0.0f);
      float4 facing = float4(u.x, -u.x, u.y, -u.y);
      float4 span = float4(float2(halfSize.x), float2(mix(shorter, halfSize.y, 0.6f)));

      for (int i = 0; i < 4; i++) {
        float lamp = skySoftStep(facing[i] - from, 0.42f) / brightest;
        float reach = ((0.14f + 0.42f * lamp) * mix(0.55f, 1.15f, fill) + 0.75f * full + 0.8f * high * lamp)
          * mix(0.75f, 1.5f, softness)
          * span[i]
          * (1.0f + 0.25f * skyDrift(p, float(i) * 7.0f, point.motion))
          * exp(0.30f * skyAir(p * 0.6f, float(i) + 9.0f, point.motion))
          * (1.0f - 0.18f * point.pulled);
        shadow *= 1.0f - 0.95f * lamp * lengthwise
          * exp(-distances[i] * distances[i] / (2.0f * reach * reach));
      }
    }
    return 0.08f + 0.85f * (1.0f - shadow) + 0.06f * s + 0.18f * high;
  }
};

// MARK: - Color

/// The palette's color as linear red, green and blue.
static inline float3 skyLinearRGB(float3 oklab) {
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

/// Takes linear Display P3 to linear sRGB, which the surface is drawn in. Colors
/// beyond sRGB come out with a component below zero, and must not be clamped.
static inline float3 skyLinearSRGB(float3 displayP3) {
  return float3(
    1.2249401763f * displayP3.r - 0.2249401763f * displayP3.g,
    -0.0420569547f * displayP3.r + 1.0420569547f * displayP3.g,
    -0.0196375546f * displayP3.r - 0.0786360456f * displayP3.g + 1.0982736001f * displayP3.b);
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

/// The light of one of the palette's Oklab colors, at the brightness it has on the
/// display. `exposure` multiplies the brightest light.
static inline float3 skyStopLight(float3 oklab, float exposure) {
  float3 light = skyRollOff(skyLinearRGB(oklab));
  // The boost grows with the light, so the shadow keeps its depth beside it.
  float glow = smoothstep(0.25f, 1.0f, max3(light.r, light.g, light.b));
  return light * mix(1.0f, exposure, glow);
}

/// The sky's light at `t`, where neighboring lights overlap as wide Gaussians.
///
/// `lights` holds the `skyStopLight` of the five colors, from the shadow to the
/// source. They add up like lights, in linear values. Blended as colors, blue and
/// gold would meet in a dark gray. As lights they meet in a white between the two in
/// brightness.
static inline float3 skyRamp(device const float *lights, float t) {
  float3 sum = float3(0.0f);
  float total = 0.0f;
  for (int i = 0; i < 5; i++) {
    float d = saturate(t) * 4.0f - float(i);
    float weight = exp(-d * d * 1.1f);
    sum += weight * float3(lights[i * 3], lights[i * 3 + 1], lights[i * 3 + 2]);
    total += weight;
  }
  return sum / total;
}

/// Noise worth one step of 8-bit Display P3, which breaks up banding.
///
/// The step is converted to linear light through the slope of the curve that
/// Display P3 shares with sRGB.
/// The same noise added in linear light would be up to 13 steps tall near
/// black, and would make the dark side glow.
static inline float3 skyDither(float3 color, float2 pixel) {
  float noise = fract(52.9829189f * fract(dot(pixel, float2(0.06711056f, 0.00583715f)))) - 0.5f;
  float3 slope = select(2.2749f * pow(color, 7.0f / 12.0f), float3(1.0f / 12.92f), color <= 0.0031308f);
  float3 isLit = step(1.5f / 255.0f / 12.92f, color);
  return color + noise / 255.0f * slope * isLit;
}

// MARK: - Scene

/// The field at `p`, before it is colored.
///
/// `day` is the number of a `SkyPattern`'s day, and `pattern` holds its bends and
/// its strength. `sun` holds the direction (right, up), the fill and the height;
/// `moon` holds the direction, the fill and the fullness. `size` is the size of
/// the pane, and `isCapsule` is 1 when it is a capsule. `skyPull` tells about `pulls`.
template <typename Form>
static float skyLevel(
  float2 p,
  float2 size,
  float time,
  float day,
  float4 pattern,
  float4 sun,
  float4 moon,
  float moonPresence,
  float borderSpread,
  float isCapsule,
  device const float *pulls,
  int pullValueCount
) {
  float2 pull = skyPull(p, pulls, pullValueCount);
  p -= pull;

  SkyMotion motion;
  motion.time = time;
  motion.day = uint(int(day));
  motion.bends = pattern.xyz;
  motion.strength = pattern.w;

  SkyPoint point;
  point.p = p;
  point.bend = skyBend(p, motion);
  point.halfSize = 0.5f * size / min(size.x, size.y);
  point.isCapsule = isCapsule > 0.5f;
  point.motion = motion;
  point.sunShare = 1.0f - moonPresence;
  point.sunHeight = sun.w;
  point.borderSpread = borderSpread;
  point.pulled = 1.0f - exp(-dot(pull, pull) / 0.09f);

  // The light's direction itself sways a little.
  float sway = 0.08f * skyAir(float2(0.37f, 0.71f), 1.0f, motion);

  float t = 0.0f;
  if (moonPresence < 1.0f) {
    float2 u = skyTurn(sun.xy, sway);
    point.stir = skyOoze(p, u, motion);
    t += (1.0f - moonPresence) * Form::field(point, u, sun.z);
  }
  if (moonPresence > 0.0f) {
    // A full moon has no dark side: light fills the display and only a faint
    // sway is left.
    float whole = 0.97f + 0.05f * skyAir(p * 0.7f, 4.0f, motion) + 0.04f * p.y;
    float2 u = skyTurn(moon.xy, sway);
    point.stir = skyOoze(p, u, motion);
    t += moonPresence * mix(Form::field(point, u, moon.z), whole, moon.w);
  }

  // Each border between two colors bends by its own amount, so the bands pull
  // apart and close up.
  t += 1.3f * t * t * (1.0f - t) * (1.0f - t) * skyWave(p * 1.2f, 25.0f, motion);
  return t + 0.05f * skyDrift(p, 9.0f, motion);
}

/// The light at `position`, in linear Display P3.
///
/// `skyRamp` tells about `lights`, and `skyLevel` about the rest.
template <typename Form>
static float3 skyScene(
  float2 position,
  float2 size,
  float displayScale,
  float time,
  float day,
  float4 pattern,
  float4 sun,
  float4 moon,
  float moonPresence,
  float borderSpread,
  float isCapsule,
  device const float *lights
) {
  float shorterSide = min(size.x, size.y);
  float2 p = float2(position.x - 0.5f * size.x, 0.5f * size.y - position.y) / shorterSide;
  float level = skyLevel<Form>(
    p, size, time, day, pattern, sun, moon, moonPresence, borderSpread, isCapsule, nullptr,
    0);
  float3 color = skyRamp(lights, level);
  // The palette was picked as sRGB numbers. Read as Display P3 they keep their
  // grays and their steps, and every hue gains the depth that sRGB cannot hold.
  return skyDither(color, position * displayScale);
}

#ifdef __METAL_VERSION__

// In the app the light is drawn in two steps. The field takes most of the work and
// has no fine detail, so the first step calculates it for few cells only. The second
// one reads between the cells and colors every pixel.
//
// The first cell lies on one edge of the pane and the last on the other.

/// The field in the cell at `position`, for `skyLight` to read.
template <typename Form>
static half4 skyCell(
  float2 position,
  float2 cells,
  float2 size,
  float displayScale,
  float time,
  float day,
  float4 pattern,
  float4 sun,
  float4 moon,
  float moonPresence,
  float borderSpread,
  float isCapsule,
  device const float *pulls,
  int pullValueCount
) {
  float2 place = (position * displayScale - 0.5f) / (cells - 1.0f) * size;
  float2 p = float2(place.x - 0.5f * size.x, 0.5f * size.y - place.y) / min(size.x, size.y);
  float level = skyLevel<Form>(
    p, size, time, day, pattern, sun, moon, moonPresence, borderSpread, isCapsule, pulls,
    pullValueCount);
  // One `half` is too coarse for a smooth light. The second holds what it rounds off.
  half rounded = half(level);
  return half4(rounded, half((level - float(rounded)) * 1024.0f), 0.0h, 1.0h);
}

[[ stitchable ]] half4 skyFieldEdge(
  float2 position,
  half4 currentColor,
  float2 cells,
  float2 size,
  float displayScale,
  float time,
  float day,
  float4 pattern,
  float4 sun,
  float4 moon,
  float moonPresence,
  float borderSpread,
  float isCapsule,
  device const float *pulls,
  int pullValueCount
) {
  return skyCell<SkyEdge>(
    position, cells, size, displayScale, time, day, pattern, sun, moon, moonPresence,
    borderSpread, isCapsule, pulls, pullValueCount);
}

[[ stitchable ]] half4 skyFieldSides(
  float2 position,
  half4 currentColor,
  float2 cells,
  float2 size,
  float displayScale,
  float time,
  float day,
  float4 pattern,
  float4 sun,
  float4 moon,
  float moonPresence,
  float borderSpread,
  float isCapsule,
  device const float *pulls,
  int pullValueCount
) {
  return skyCell<SkySides>(
    position, cells, size, displayScale, time, day, pattern, sun, moon, moonPresence,
    borderSpread, isCapsule, pulls, pullValueCount);
}

/// Colors the field that lies in the `cells` at the top left of `layer`.
///
/// `headroomTag` is never read. SwiftUI renders in EDR because it receives it.
[[ stitchable ]] half4 skyLight(
  float2 position,
  SwiftUI::Layer layer,
  float2 cells,
  float2 size,
  float displayScale,
  device const float *lights,
  int lightValueCount,
  half4 headroomTag
) {
  half4 field = layer.sample((position / size * (cells - 1.0f) + 0.5f) / displayScale);
  float level = float(field.r) + float(field.g) / 1024.0f;
  float3 color = skyDither(skyRamp(lights, level), position * displayScale);
  return half4(half3(skyLinearSRGB(color)), 1.0h);
}

#endif
