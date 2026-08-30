#version 460 core

#include <flutter/runtime_effect.glsl>

uniform sampler2D uImage;
uniform vec2 uSize;      // 图片显示区尺寸（px）
uniform vec2 uOffset;    // 图片显示区左上角在画布中的偏移（px）
uniform float uStrength; // 滤镜总强度 0..1
uniform vec3 uColorMul;  // 通道增益
uniform vec3 uColorAdd;  // 通道偏移
uniform float uGamma;    // 伽马
uniform float uFade;     // 黑位提升（褪色感）
uniform float uGrain;    // 胶片颗粒
uniform float uVignette; // 暗角
uniform float uSat;      // 饱和度（0 = 黑白）
uniform float uSeed;     // 颗粒种子（保证同图同参结果一致）

out vec4 fragColor;

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7)) + uSeed) * 43758.5453);
}

void main() {
  vec2 fc = FlutterFragCoord().xy;
  vec2 uv = (fc - uOffset) / uSize;
  vec3 img = texture(uImage, uv).rgb;

  vec3 c = clamp(img, 0.0, 1.0);
  float luma = dot(c, vec3(0.299, 0.587, 0.114));
  c = mix(vec3(luma), c, uSat);
  c = c * uColorMul + uColorAdd;
  c = pow(max(c, vec3(0.0)), vec3(1.0 / max(uGamma, 0.1)));
  c = c * (1.0 - uFade) + uFade;

  c += (hash(fc) - 0.5) * uGrain;

  vec2 q = uv - 0.5;
  c *= 1.0 - uVignette * dot(q, q) * 2.4;

  fragColor = vec4(clamp(mix(img, c, uStrength), 0.0, 1.0), 1.0);
}
