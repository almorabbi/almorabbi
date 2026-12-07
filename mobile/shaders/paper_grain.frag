#version 460 core

// Official Flutter Impeller RuntimeEffect shader for «ورق مقصوص» Canson paper
// fiber texture. Ready for optional linking in pubspec.yaml `flutter: shaders:`.
//
// Rules enforced (almorabbi-tactile-craft):
//   - Uses FlutterFragCoord() from <flutter/runtime_effect.glsl> (never gl_FragCoord)
//   - Deterministic hash12 + 4-octave fBm (<= 6 octaves)
//   - Outputs premultiplied alpha fragColor

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec4 uBaseColor;
uniform float uIntensity;
uniform float uScale;

out vec4 fragColor;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float valueNoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);

  float a = hash12(i);
  float b = hash12(i + vec2(1.0, 0.0));
  float c = hash12(i + vec2(0.0, 1.0));
  float d = hash12(i + vec2(1.0, 1.0));

  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// 4-octave fBm (<= 6 octaves) with slight anisotropy modelling pressed cotton paper pulp.
float fbmPaperGrain(vec2 p) {
  float acc = 0.0;
  float amp = 0.5;
  mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);

  for (int octave = 0; octave < 4; octave++) {
    acc += amp * valueNoise(p * vec2(1.0, 1.65));
    p = rot * p * 2.03 + vec2(17.1, 31.7);
    amp *= 0.5;
  }
  return acc;
}

void main() {
  vec2 fragCoord = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  float scale = max(uScale, 0.001);
  vec2 uv = (fragCoord / safeSize) * scale;

  float fiber = fbmPaperGrain(uv * 24.0);
  float microSpeck = hash12(floor(fragCoord * 0.75)) - 0.5;
  float grain = ((fiber - 0.5) * 0.78 + microSpeck * 0.22) * clamp(uIntensity, 0.0, 0.25);

  float alpha = clamp(uBaseColor.a, 0.0, 1.0);
  vec3 rgb = clamp(uBaseColor.rgb + vec3(grain), 0.0, 1.0);

  // Premultiplied alpha required by Impeller RuntimeEffect.
  fragColor = vec4(rgb * alpha, alpha);
}
