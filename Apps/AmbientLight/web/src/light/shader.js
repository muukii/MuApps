// A port of `SkyLight.metal` to GLSL ES 3.00, name by name and in the same order.
// That file explains the light; the comments here only cover what differs. The pull
// of a finger is left out, because this light has none. After a change there, change
// this too and run the comparison in `tests/light.html`.

export const vertexShader = `#version 300 es
void main() {
  // One triangle that covers the canvas.
  gl_Position = vec4(gl_VertexID == 1 ? 3.0 : -1.0, gl_VertexID == 2 ? 3.0 : -1.0, 0.0, 1.0);
}`;

/** @param {"edge" | "sides"} form */
export const fragmentShader = (form) => `#version 300 es
precision highp float;
precision highp int;

#define M_PI_F 3.14159265358979323846
#define saturate(x) clamp(x, 0.0, 1.0)
#define FIELD ${form === "edge" ? "skyEdgeField" : "skySidesField"}

uniform vec2 size;
uniform float displayScale;
uniform float time;
uniform float day;
uniform vec4 pattern;
uniform vec4 sun;
uniform vec4 moon;
uniform float moonPresence;
uniform float borderSpread;
uniform float isCapsule;
uniform vec3 stops[5];

out vec4 fragmentColor;

// MARK: - Noise

struct SkyMotion {
  float time;
  uint day;
  vec3 bends;
  float strength;
};

float skyHash(int x, int y, int z, uint day) {
  uint h = (uint(x) * 0x9E3779B1u + uint(y) * 0x85EBCA77u + uint(z) * 0xC2B2AE3Du)
    ^ (day * 0x27D4EB2Fu);
  h = (h ^ (h >> 16)) * 0x21F0AAADu;
  h = (h ^ (h >> 15)) * 0xD35A2D97u;
  h ^= h >> 15;
  return float(h >> 8) / 16777216.0;
}

float skyNoise(vec3 p, SkyMotion motion) {
  vec3 cell = floor(p);
  vec3 f = p - cell;
  f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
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
  return mix(0.5, noise, motion.strength);
}

// MARK: - Motion

float skyDrift(vec2 p, float seed, SkyMotion motion) {
  return skyNoise(vec3(p * 0.7 + seed, motion.time * 0.03), motion) - 0.5;
}

float skyAir(vec2 p, float seed, SkyMotion motion) {
  return (skyNoise(vec3(p + seed * 7.3, motion.time * 0.04 + seed), motion) * 4.0
    + skyNoise(vec3(p * 1.7 + seed * 3.1, motion.time * 0.09 + seed), motion) * 2.0
    + skyNoise(vec3(p * 2.3 - seed, motion.time * 0.20 + seed), motion)
    - 3.5) / 2.2;
}

float skyWave(vec2 p, float seed, SkyMotion motion) {
  return skyNoise(vec3(p + seed * 5.7, motion.time * 0.05 + seed), motion) * 2.0 - 1.0;
}

vec2 skySlide(vec2 p, float angle, float size, float wavelength, float seed, SkyMotion motion) {
  vec2 e = vec2(cos(angle), sin(angle));
  float swing = 0.17 * skyWave(vec2(seed * 0.37), seed, motion);
  return p + size * e
    * sin(2.0 * M_PI_F * (dot(p, vec2(-e.y, e.x)) / wavelength + swing));
}

vec2 skyBend(vec2 p, SkyMotion motion) {
  vec3 size = vec3(0.12, 0.10, 0.03) * motion.bends * motion.strength;
  vec2 q = skySlide(p, 1.75, size.x, 1.25, 31.0, motion);
  q = skySlide(q, 0.35, size.y, 1.70, 32.0, motion);
  q = skySlide(q, 2.60, size.z, 0.95, 33.0, motion);
  return q - p;
}

float skyBreath(SkyMotion motion) {
  float phase = fract(motion.time / 10.0);
  float cycle = phase < 0.4 ? phase / 0.8 : 0.5 + (phase - 0.4) / 1.2;
  float depth = mix(0.55, 1.0, skyNoise(vec3(5.0, 11.0, motion.time * 0.06), motion));
  return -depth * cos(2.0 * M_PI_F * cycle);
}

vec2 skyOoze(vec2 p, vec2 u, SkyMotion motion) {
  vec2 across = vec2(-u.y, u.x);
  SkyMotion late = motion;
  late.time -= 2.5 * (0.5 - dot(p, u));
  vec2 q = vec2(1.5 * dot(p, across), 0.5 * dot(p, u));
  q.x += 0.5 * (skyNoise(vec3(q * 0.8 + 97.0, late.time * 0.09), late) - 0.5);
  float lobe = skyNoise(vec3(q + 101.0, late.time * 0.15), late) - 0.5;
  float bulge = skyNoise(vec3(q * 1.8 + 113.0, late.time * 0.22), late) - 0.5;
  float lean = skyNoise(vec3(q + 127.0, late.time * 0.12), late) - 0.5;
  return (0.26 * lobe + 0.07 * bulge + 0.018 * skyBreath(late)) * u + 0.16 * lean * across;
}

vec2 skyTurn(vec2 u, float angle) {
  return vec2(u.x * cos(angle) - u.y * sin(angle), u.x * sin(angle) + u.y * cos(angle));
}

// MARK: - Shape

float skyErf(float x) {
  float a = abs(x);
  float t = 1.0 + a * (0.278393 + a * (0.230389 + a * (0.000972 + a * 0.078108)));
  t *= t;
  return sign(x) * (1.0 - 1.0 / (t * t));
}

float skySoftStep(float d, float sigma) {
  return 0.5 + 0.5 * skyErf(d / (sigma * 1.4142));
}

struct SkyPoint {
  vec2 p;
  vec2 bend;
  vec2 stir;
  vec2 halfSize;
  bool isCapsule;
  SkyMotion motion;
  float sunShare;
  float sunHeight;
};

float skyAlong(SkyPoint point, vec2 q, vec2 u) {
  float shorter = min(point.halfSize.x, point.halfSize.y);
  float span = point.isCapsule
    ? dot(abs(u), point.halfSize - shorter) + shorter
    : dot(abs(u), point.halfSize);
  return dot(q, u) / span;
}

float skyDepth(SkyPoint point) {
  if (point.isCapsule) {
    float shorter = min(point.halfSize.x, point.halfSize.y);
    vec2 core = point.halfSize - shorter;
    return shorter - length(point.p - clamp(point.p, -core, core));
  }
  vec2 rim = point.halfSize - abs(point.p);
  return min(rim.x, rim.y);
}

float skyEdgeField(SkyPoint point, vec2 u, float fill) {
  const float softness = 0.20;
  vec2 p = point.p + point.bend + point.stir;
  float s = skyAlong(point, p, u);
  float border = (1.0 - 2.0 * fill) * 0.8
    + 0.07 * skyDrift(p, 0.0, point.motion)
    + 0.16 * skyAir(p * 0.7, 3.0, point.motion)
    - 0.10 * borderSpread;
  float blur = mix(0.16, 0.62, softness)
    * exp(0.40 * skyAir(p * 0.7, 4.0, point.motion))
    * (1.0 + 0.60 * borderSpread);
  float lit = 0.93 - 0.10 * borderSpread;
  float slope = 0.07 + 0.10 * borderSpread;
  return mix(0.10, lit, skySoftStep(s - border, blur)) + slope * s;
}

float skySidesField(SkyPoint point, vec2 u, float fill) {
  const float softness = 0.30;
  vec2 halfSize = point.halfSize;
  float depth = skyDepth(point);
  vec2 p = point.p
    + 0.7 * point.bend * smoothstep(0.0, 0.5, depth)
    + 1.3 * point.stir * smoothstep(0.0, 0.34, depth);

  float moonShare = 1.0 - point.sunShare;
  float high = point.sunShare * point.sunHeight;
  float shorter = min(halfSize.x, halfSize.y);
  float s = skyAlong(point, p, u);
  float from = mix((1.0 - 2.0 * fill) * 0.9, 0.2, point.sunShare);
  float full = smoothstep(0.60, 1.0, fill) * moonShare;
  float lengthwise = mix(skySoftStep(s - from + 0.35, 0.55), 1.0, full);

  float shadow = 1.0;
  if (point.isCapsule) {
    float e = 0.35 * shorter;
    vec2 core = halfSize - shorter;
    vec2 q = 0.5 * (sqrt((p + core) * (p + core) + e * e) - sqrt((p - core) * (p - core) + e * e));
    vec2 v = p - q;
    float l = sqrt(dot(v, v) + e * e);
    float lamp = skySoftStep(dot(v / l, u) - from, 0.42) / skySoftStep(0.94 - from, 0.42);
    float inward = max(shorter - (l - e) * shorter / (sqrt(shorter * shorter + e * e) - e), 0.0);
    float reach = ((0.14 + 0.42 * lamp) * mix(0.55, 1.15, fill) + 1.5 * full + 0.8 * high * lamp)
      * mix(0.75, 1.5, softness)
      * shorter
      * (1.0 + 0.25 * skyDrift(p, 3.0, point.motion))
      * exp(0.30 * skyAir(p * 0.6, 9.0, point.motion));
    shadow = 1.0 - 0.95 * min(lamp, 1.05) * lengthwise
      * exp(-inward * inward / (2.0 * reach * reach));
  } else {
    float brightest = skySoftStep(max(abs(u.x), abs(u.y)) - from, 0.42);

    // Right, left, top, bottom.
    vec4 distances = vec4(halfSize.x - p.x, halfSize.x + p.x, halfSize.y - p.y, halfSize.y + p.y);
    vec4 facing = vec4(u.x, -u.x, u.y, -u.y);
    vec4 span = vec4(vec2(halfSize.x), vec2(mix(shorter, halfSize.y, 0.6)));

    for (int i = 0; i < 4; i++) {
      float lamp = skySoftStep(facing[i] - from, 0.42) / brightest;
      float reach = ((0.14 + 0.42 * lamp) * mix(0.55, 1.15, fill) + 0.75 * full + 0.8 * high * lamp)
        * mix(0.75, 1.5, softness)
        * span[i]
        * (1.0 + 0.25 * skyDrift(p, float(i) * 7.0, point.motion))
        * exp(0.30 * skyAir(p * 0.6, float(i) + 9.0, point.motion));
      shadow *= 1.0 - 0.95 * lamp * lengthwise
        * exp(-distances[i] * distances[i] / (2.0 * reach * reach));
    }
  }
  return 0.08 + 0.85 * (1.0 - shadow) + 0.06 * s + 0.18 * high;
}

// MARK: - Color

vec3 skyLinearRGB(vec3 oklab) {
  vec3 lms = vec3(
    oklab.x + 0.3963377774 * oklab.y + 0.2158037573 * oklab.z,
    oklab.x - 0.1055613458 * oklab.y - 0.0638541728 * oklab.z,
    oklab.x - 0.0894841775 * oklab.y - 1.2914855480 * oklab.z);
  lms = lms * lms * lms;
  return max(vec3(
    4.0767416621 * lms.x - 3.3077115913 * lms.y + 0.2309699292 * lms.z,
    -1.2684380046 * lms.x + 2.6097574011 * lms.y - 0.3413193965 * lms.z,
    -0.0041960863 * lms.x - 0.7034186147 * lms.y + 1.7076147010 * lms.z), 0.0);
}

vec3 skyRollOff(vec3 color) {
  float peak = max(color.r, max(color.g, color.b));
  if (peak <= 0.8) {
    return color;
  }
  float limited = 0.8 + 0.2 * (1.0 - exp(-(peak - 0.8) / 0.2));
  return mix(color * limited / peak, vec3(limited), 0.35 * smoothstep(1.0, 2.5, peak));
}

vec3 skyRamp(float t) {
  vec3 sum = vec3(0.0);
  float total = 0.0;
  for (int i = 0; i < 5; i++) {
    float d = saturate(t) * 4.0 - float(i);
    float weight = exp(-d * d * 1.1);
    sum += weight * skyRollOff(skyLinearRGB(stops[i]));
    total += weight;
  }
  return sum / total;
}

/// A canvas takes values on the curve that Display P3 shares with sRGB, so the noise
/// is added there, where one step of 8 bits is equally large everywhere.
vec3 skyEncoded(vec3 color, vec2 pixel) {
  float noise = fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715)))) - 0.5;
  vec3 encoded = mix(
    1.055 * pow(color, vec3(1.0 / 2.4)) - 0.055, 12.92 * color, lessThanEqual(color, vec3(0.0031308)));
  vec3 isLit = step(1.5 / 255.0 / 12.92, color);
  return encoded + noise / 255.0 * isLit;
}

// MARK: - Scene

void main() {
  // The canvas counts its pixels from the bottom.
  vec2 position = vec2(gl_FragCoord.x / displayScale, size.y - gl_FragCoord.y / displayScale);
  float shorterSide = min(size.x, size.y);
  vec2 p = vec2(position.x - 0.5 * size.x, 0.5 * size.y - position.y) / shorterSide;

  SkyMotion motion;
  motion.time = time;
  motion.day = uint(int(day));
  motion.bends = pattern.xyz;
  motion.strength = pattern.w;

  SkyPoint point;
  point.p = p;
  point.bend = skyBend(p, motion);
  point.halfSize = 0.5 * size / shorterSide;
  point.isCapsule = isCapsule > 0.5;
  point.motion = motion;
  point.sunShare = 1.0 - moonPresence;
  point.sunHeight = sun.w;

  float sway = 0.08 * skyAir(vec2(0.37, 0.71), 1.0, motion);

  float t = 0.0;
  if (moonPresence < 1.0) {
    vec2 u = skyTurn(sun.xy, sway);
    point.stir = skyOoze(p, u, motion);
    t += (1.0 - moonPresence) * FIELD(point, u, sun.z);
  }
  if (moonPresence > 0.0) {
    float whole = 0.97 + 0.05 * skyAir(p * 0.7, 4.0, motion) + 0.04 * p.y;
    vec2 u = skyTurn(moon.xy, sway);
    point.stir = skyOoze(p, u, motion);
    t += moonPresence * mix(FIELD(point, u, moon.z), whole, moon.w);
  }

  t += 1.3 * t * t * (1.0 - t) * (1.0 - t) * skyWave(p * 1.2, 25.0, motion);

  vec3 color = skyRamp(t + 0.05 * skyDrift(p, 9.0, motion));
  fragmentColor = vec4(skyEncoded(color, position * displayScale), 1.0);
}`;
