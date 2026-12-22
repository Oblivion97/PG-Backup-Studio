#version 460 core
// The edge of a glass lens: near the rim the picture behind bends outward and splits slightly by
// colour; the middle stays clear.
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;    // of the picture behind, set by Flutter
uniform vec4 uRect;    // the glass in that picture: x, y, width, height
uniform float uRadius;
uniform float uBand;
uniform float uStrength;
uniform float uChroma;
uniform float uSaturation;
uniform float uBrightness;
uniform sampler2D uBehind;

out vec4 colour;

float sdf(vec2 p) {
  vec2 q = abs(p - uRect.zw * 0.5) - (uRect.zw * 0.5 - uRadius);
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - uRadius;
}

vec4 behind(vec2 at) {
  // Nothing exists past the edge of the screen: use the last pixel there.
  vec2 uv = clamp(at, vec2(1.0), uSize - 1.0) / uSize;
  // Flutter's documentation asks for a flip on OpenGL; Flutter 3.47 already does it itself.
  return texture(uBehind, uv);
}

void main() {
  vec2 at = FlutterFragCoord().xy;
  vec2 p = at - uRect.xy;
  float inside = -sdf(p);
  vec2 n = vec2(sdf(p + vec2(1.0, 0.0)) - sdf(p - vec2(1.0, 0.0)), sdf(p + vec2(0.0, 1.0)) - sdf(p - vec2(0.0, 1.0)));
  n /= max(length(n), 0.0001);
  float t = clamp(1.0 - inside / uBand, 0.0, 1.0);
  vec2 off = n * (t * t * (3.0 - 2.0 * t)) * uStrength;
  vec4 g = behind(at + off);
  vec3 c = vec3(behind(at + off * (1.0 + uChroma)).r, g.g, behind(at + off * (1.0 - uChroma)).b);
  float light = dot(c, vec3(0.299, 0.587, 0.114));
  c = clamp(mix(vec3(light), c, uSaturation) * uBrightness, 0.0, 1.0);
  colour = vec4(c * g.a, g.a);
}
