#include <metal_stdlib>
using namespace metal;

// A sun and a moon floating in black, drawn in linear light.
//
// Techniques behind the look, written from scratch for this app:
// - Solar limb darkening: a quadratic law, stronger in blue than in red. The
//   real edge falls to about 30% of the centre; it is kept near 75% here so the
//   disc stays brighter than its own glow.
// - Lunar shading: Lommel–Seeliger reflectance, which keeps a full moon flat
//   and bright to its edge instead of shading it like a plaster ball.
// - Lunar seas: soft ellipses at their real selenographic positions, roughened
//   with noise.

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

static inline float skyFbm(float3 p, int octaves) {
  float sum = 0.0f;
  float weight = 0.5f;
  float total = 0.0f;
  for (int i = 0; i < octaves; i++) {
    sum += weight * skyNoise(p);
    total += weight;
    weight *= 0.5f;
    p = p.yzx * 2.03f + 17.1f;
  }
  return sum / total;
}

// MARK: - Glow

/// Light scattered around a disc: a tight aureole and a wide, faint veil.
/// `d` is the distance from the disc's edge in radii. The glow ends at `room`,
/// the distance to the nearest edge of the display, so it always stays round.
static inline float skyHalo(float d, float room) {
  d = max(d, 0.0f);
  float fade = 1.0f - smoothstep(0.0f, room, d);
  float veil = 1.0f / (1.0f + 1.9f * d);
  return (0.38f * exp(-4.5f * d) + 0.30f * veil * veil) * fade;
}

/// Distance from a disc's edge to the nearest edge of the display, in radii.
static inline float skyRoom(float2 center, float2 size, float radius) {
  float2 nearest = min(center, size - center);
  return max(min(nearest.x, nearest.y) / radius - 1.1f, 0.1f);
}

/// A smooth `max(x, 0)`, which leaves no crease where the horizon lies.
static inline float softPositive(float x) {
  return log(1.0f + exp(7.0f * clamp(x, -8.0f, 8.0f))) / 7.0f;
}

// MARK: - Sun

static inline float3 sunDisc(float2 q, float r, float3 color, float time) {
  float mu = sqrt(max(1.0f - r * r, 0.0f));
  float k = 1.0f - mu;
  float3 limb = 1.0f - float3(0.08f, 0.13f, 0.20f) * k - float3(0.10f, 0.14f, 0.20f) * k * k;

  // Broad convection that turns over across tens of seconds.
  float3 surface = float3(q, mu) * 2.1f;
  float cells = skyFbm(surface + float3(0.0f, 0.0f, time * 0.035f), 4);
  float texture = 1.0f + 0.34f * (cells - 0.5f);
  return color * limb * texture;
}

// MARK: - Moon

/// One lunar sea: selenographic latitude, longitude and radius in degrees, and depth.
constant float4 lunarSeas[] = {
  float4( 33.0f, -16.0f, 19.0f, 1.00f),  // Imbrium
  float4( 28.0f,  17.0f, 11.5f, 1.00f),  // Serenitatis
  float4(  8.0f,  31.0f, 14.5f, 1.00f),  // Tranquillitatis
  float4( 17.0f,  59.0f,  8.5f, 1.00f),  // Crisium
  float4( -5.0f,  51.0f, 12.0f, 0.80f),  // Fecunditatis
  float4(-15.0f,  35.0f,  6.5f, 0.85f),  // Nectaris
  float4( 20.0f, -56.0f, 17.0f, 0.85f),  // Procellarum, north
  float4( -4.0f, -44.0f, 17.0f, 0.80f),  // Procellarum, south
  float4(-24.0f, -39.0f,  7.5f, 0.95f),  // Humorum
  float4(-20.0f, -16.0f, 12.5f, 0.75f),  // Nubium
  float4( 56.0f,   2.0f,  8.0f, 0.45f),  // Frigoris, centre
  float4( 57.0f, -28.0f,  8.0f, 0.40f),  // Frigoris, west
  float4( 11.0f,   3.0f,  6.5f, 0.60f),  // Vaporum
};

static inline float3 lunarPoint(float latitude, float longitude) {
  float2 a = float2(latitude, longitude) * (M_PI_F / 180.0f);
  return float3(cos(a.x) * sin(a.y), sin(a.x), cos(a.x) * cos(a.y));
}

/// Relative reflectance at a point of the near side; `s` is a unit vector with
/// lunar north up and lunar east to the right.
static inline float lunarAlbedo(float3 s) {
  float3 warp = float3(
    skyFbm(s * 4.0f, 4),
    skyFbm(s * 4.0f + 31.0f, 4),
    skyFbm(s * 4.0f + 67.0f, 4)) - 0.5f;
  float3 p = normalize(s + warp * 0.34f);

  float land = 1.0f;
  for (uint i = 0; i < sizeof(lunarSeas) / sizeof(lunarSeas[0]); i++) {
    float4 sea = lunarSeas[i];
    float angle = acos(clamp(dot(p, lunarPoint(sea.x, sea.y)), -1.0f, 1.0f)) * (180.0f / M_PI_F);
    land *= 1.0f - sea.w * (1.0f - smoothstep(0.50f, 1.35f, angle / sea.z));
  }

  float highlands = 0.90f + 0.26f * (skyFbm(s * 11.0f, 4) - 0.5f);
  float seas = 0.47f + 0.20f * (skyFbm(s * 7.0f + 5.0f, 3) - 0.5f);
  float albedo = mix(seas, highlands, land);

  // Tycho and Copernicus, the young craters that stay bright at full moon.
  float tycho = acos(clamp(dot(s, lunarPoint(-43.0f, -11.0f)), -1.0f, 1.0f));
  float copernicus = acos(clamp(dot(s, lunarPoint(10.0f, -20.0f)), -1.0f, 1.0f));
  albedo += 0.16f * exp(-tycho * tycho * 45.0f) + 0.16f * exp(-copernicus * copernicus * 160.0f);
  return albedo;
}

static inline float3 moonDisc(float2 q, float r, float3 color, float3 light, float tilt) {
  float3 n = float3(q, sqrt(max(1.0f - r * r, 0.0f)));
  float c = cos(tilt);
  float si = sin(tilt);
  float3 s = float3(c * n.x + si * n.y, -si * n.x + c * n.y, n.z);
  float albedo = lunarAlbedo(s);

  // Relief only shows where sunlight grazes the ground, along the terminator.
  float incidence = dot(n, light);
  float relief = (skyFbm(s * 15.0f, 3) - 0.5f) * 0.10f * exp(-incidence * incidence * 14.0f);
  float mu0 = max(incidence + relief, 0.0f);
  // Soften the terminator, but not the limb, where light also arrives low.
  float softness = mix(0.02f, 0.30f, n.z);
  float lit = 2.0f * mu0 / (mu0 + n.z + 0.01f) * smoothstep(0.0f, softness, mu0);

  // Sunlight returned by the Earth, strongest around new moon.
  float earthshine = 0.030f * saturate(0.5f - 0.5f * light.z);
  return albedo * (color * min(lit, 1.15f) + float3(0.50f, 0.72f, 1.0f) * earthshine);
}

// MARK: - Scene

/// `exposure` is a headroom-tagged linear gray. Its value is the brightest
/// output the display accepts now; its tag makes SwiftUI render in EDR.
///
/// The result is exactly black on and beyond an ellipse inset from the display's
/// edges, so no light ever reveals the outline of the screen.
[[ stitchable ]] half4 skyLight(
  float2 position,
  half4 currentColor,
  float2 size,
  float time,
  float2 geometry,      // disc radius, horizon height
  float4 sun,           // centre, intensity, horizon strength
  float3 sunColor,
  float4 moon,          // centre, intensity, horizon strength
  float3 moonColor,
  float3 moonLight,
  float moonTilt,
  float2 ambience,      // afterglow, night glow
  half4 exposure
) {
  float shorterSide = min(size.x, size.y);
  float2 fromCenter = (position - size * 0.5f) / (size * 0.5f - shorterSide * 0.035f);
  float reach = 1.0f - dot(fromCenter, fromCenter);
  if (reach <= 0.0f) {
    return half4(0.0h, 0.0h, 0.0h, 1.0h);
  }
  float window = smoothstep(0.0f, 0.75f, reach);

  float radius = geometry.x;
  float horizon = geometry.y;
  // Positive above the horizon, in radii.
  float height = (horizon - position.y) / radius;
  // Discs sink through a soft edge; glow continues below it and dies away, so
  // the horizon is felt without ever becoming a line.
  float above = smoothstep(-0.22f, 0.18f, height);
  float depth = softPositive(-height);
  float beneath = exp(-1.8f * depth);

  float3 light = float3(0.0f);

  if (sun.z > 0.0f) {
    float2 q = float2(position.x - sun.x, sun.y - position.y) / radius;
    // Refraction flattens the low sun.
    q.y *= 1.0f + 0.10f * sun.w;
    float r = length(q);
    float disc = 1.0f - smoothstep(0.94f, 1.02f, r);
    float2 direction = q / max(r, 0.001f);
    float breath = skyNoise(float3(direction * 1.3f, time * 0.06f));
    // Only the part still above the horizon glows, so the rest leaves no outline.
    float d = length(float2(max(r - 1.0f, 0.0f) * (1.18f - 0.36f * breath), depth * sun.w));
    float halo = skyHalo(d, skyRoom(sun.xy, size, radius));
    // Scattering favours the longer wavelengths left in the beam.
    float3 haloColor = sunColor * mix(float3(1.0f), float3(1.0f, 0.74f, 0.46f), saturate(0.45f + 0.5f * (r - 1.0f)));
    float visible = disc * mix(1.0f, above, sun.w);
    light += sun.z * mix(
      haloColor * halo * mix(1.0f, beneath, sun.w),
      sunDisc(q, min(r, 1.0f), sunColor, time),
      visible);
  }

  if (moon.z > 0.0f) {
    float2 q = float2(position.x - moon.x, moon.y - position.y) / radius;
    float r = length(q);
    float disc = 1.0f - smoothstep(0.985f, 1.005f, r);
    float fraction = 0.5f + 0.5f * moonLight.z;
    // The glow leans toward the lit side of the disc.
    float lean = 1.0f + 0.7f * dot(q / max(r, 0.001f), moonLight.xy);
    float3 glow = moonColor * float3(0.84f, 0.90f, 1.0f) * skyHalo(length(float2(max(r - 1.0f, 0.0f), depth * moon.w)), skyRoom(moon.xy, size, radius)) * fraction * lean * 0.62f
      * mix(1.0f, beneath, moon.w);
    float visible = disc * mix(1.0f, above, moon.w);
    float3 emitted = glow;
    if (visible > 0.0f) {
      float3 surface = moonDisc(q * min(1.0f, 0.999f / max(r, 0.001f)), min(r, 0.999f), moonColor, moonLight, moonTilt);
      emitted = mix(glow, surface, visible);
    }
    light += emitted * moon.z;
  }

  if (ambience.x > 0.0f) {
    float across = (position.x - sun.x) / (size.x * 0.5f);
    float up = softPositive(height);
    float3 ember = float3(1.0f, 0.23f, 0.035f);
    float3 rose = float3(0.62f, 0.17f, 0.20f);
    float3 dusk = float3(0.10f, 0.13f, 0.34f);
    float3 tint = mix(ember, rose, smoothstep(0.0f, 1.1f, up));
    tint = mix(tint, dusk, smoothstep(0.7f, 2.4f, up));
    // Slow, broad unevenness, like thin haze over the horizon.
    float haze = 0.82f + 0.36f * skyNoise(float3(position / radius * float2(0.5f, 1.4f), time * 0.03f));
    float band = exp(-1.25f * up - 1.2f * depth) * exp(-3.6f * across * across);
    light += tint * band * haze * beneath * ambience.x * 0.30f;
  }

  if (ambience.y > 0.0f) {
    // A dim, slowly breathing pool rather than a lit sky, which would show the
    // shape of the window it is seen through.
    float2 q = (position - size * float2(0.5f, 0.46f)) / (radius * float2(1.0f, 1.12f));
    float breath = skyNoise(float3(q * 0.6f, time * 0.04f));
    light += float3(0.016f, 0.032f, 0.105f) * (0.7f + 0.6f * breath)
      * exp(-1.15f * dot(q, q)) * ambience.y;
  }

  return half4(half3(light * window * float(exposure.r)), 1.0h);
}
