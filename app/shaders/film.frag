#version 460 core

#include <flutter/runtime_effect.glsl>

// uniform 声明顺序即 Dart 侧槽位号，改动必须同步 lib/filters/film_presets.dart 的 FilmShaderSlots。
uniform sampler2D uImage;   // 原图（显示分辨率）
uniform sampler2D uAnime;   // 动漫结果（模型原始分辨率，GPU 双线性放大）
uniform vec2 uSize;         // 图片显示区尺寸（px）
uniform vec2 uOffset;       // 图片显示区左上角在画布中的偏移（px）
uniform float uAnimeStrength; // 动漫效果强度 0..1
uniform float uMode;        // 0=常规胶片 1=素描线稿 2=水彩 3=漫画 4=版画 5=蓝晒
uniform float uStrength;    // 胶片滤镜总强度 0..1
uniform vec3 uColorMul;     // 通道增益
uniform vec3 uColorAdd;     // 通道偏移
uniform float uGamma;       // 伽马
uniform float uFade;        // 黑位提升（褪色感）
uniform float uGrain;       // 胶片颗粒
uniform float uVignette;    // 暗角
uniform float uSat;         // 饱和度（0 = 黑白）
uniform float uSeed;        // 颗粒种子（同设备稳定；sin 哈希精度随 GPU 变化，跨设备不保证一致）

out vec4 fragColor;

const vec3 LUMA = vec3(0.299, 0.587, 0.114);

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7)) + uSeed) * 43758.5453);
}

// 原图与动漫结果按强度混合（动漫纹理通常只有 512，由 GPU 双线性放大）
vec3 mixedAt(vec2 uv) {
  vec3 base = texture(uImage, uv).rgb;
  if (uAnimeStrength > 0.001) {
    base = mix(base, texture(uAnime, uv).rgb, uAnimeStrength);
  }
  return base;
}

// 单通道亮度
float lumAt(vec2 uv) {
  return dot(mixedAt(uv), LUMA);
}

// 素描线稿：边缘检测 + 纸面明暗
vec3 sketch(vec2 uv, vec2 texel) {
  float g = lumAt(uv);
  float gx = lumAt(uv + vec2(texel.x, 0.0)) - lumAt(uv - vec2(texel.x, 0.0));
  float gy = lumAt(uv + vec2(0.0, texel.y)) - lumAt(uv - vec2(0.0, texel.y));
  float edge = clamp(1.0 - length(vec2(gx, gy)) * 3.2, 0.0, 1.0);
  float paper = clamp(g * 1.18 + 0.14, 0.0, 1.0);
  float v = paper * (0.30 + 0.70 * edge);
  return vec3(v);
}

// 边缘强度 0..1（用于漫画/版画描线）
float edgeAmount(vec2 uv, vec2 texel, float strength) {
  float gx = lumAt(uv + vec2(texel.x, 0.0)) - lumAt(uv - vec2(texel.x, 0.0));
  float gy = lumAt(uv + vec2(0.0, texel.y)) - lumAt(uv - vec2(0.0, texel.y));
  return clamp(length(vec2(gx, gy)) * strength, 0.0, 1.0);
}

vec3 posterize(vec3 c, float levels) {
  c = clamp(c, 0.0, 1.0);
  return floor(c * (levels - 1.0) + 0.5) / (levels - 1.0);
}

// 版画：高对比二值倾向 + 描线
vec3 woodcut(vec3 c, float edge) {
  float g = dot(clamp(c, 0.0, 1.0), LUMA);
  float v = smoothstep(0.28, 0.72, g);
  v = mix(v, 1.0 - edge, 0.35);
  return vec3(clamp(v, 0.0, 1.0));
}

// 蓝晒：明度映射为蓝白双色调
vec3 cyanotype(vec3 c) {
  float g = dot(clamp(c, 0.0, 1.0), LUMA);
  float v = pow(1.0 - g, 0.85);
  return mix(vec3(0.90, 0.96, 1.0), vec3(0.03, 0.13, 0.35), v);
}

// Kuwahara 水彩（象限方差最小者胜出）。采样必须走 mixedAt，
// 否则动漫层会在滤镜里被整层丢掉。
vec3 kuwahara(vec2 uv, vec2 texel) {
  const int R = 3;
  vec3 bestMean = vec3(0.0);
  float bestVar = 1e9;
  for (int q = 0; q < 4; q++) {
    vec2 dir = vec2(q == 0 || q == 3 ? 1.0 : -1.0, q < 2 ? 1.0 : -1.0);
    vec3 sum = vec3(0.0);
    vec3 sum2 = vec3(0.0);
    float n = 0.0;
    for (int j = 0; j <= R; j++) {
      for (int i = 0; i <= R; i++) {
        vec3 c = mixedAt(uv + vec2(float(i), float(j)) * texel * dir);
        sum += c;
        sum2 += c * c;
        n += 1.0;
      }
    }
    vec3 mean = sum / n;
    vec3 varc = abs(sum2 / n - mean * mean);
    float v = varc.r + varc.g + varc.b;
    if (v < bestVar) {
      bestVar = v;
      bestMean = mean;
    }
  }
  return bestMean;
}

void main() {
  vec2 fc = FlutterFragCoord().xy;
  vec2 uv = (fc - uOffset) / uSize;
  vec2 texel = 1.0 / uSize;

  vec3 img = mixedAt(uv);
  if (uMode > 4.5) {
    img = cyanotype(img);
  } else if (uMode > 3.5) {
    float edge = edgeAmount(uv, texel, 4.0);
    img = woodcut(img, edge);
  } else if (uMode > 2.5) {
    // 漫画：色阶分离 + 描线
    float edge = edgeAmount(uv, texel, 4.5);
    vec3 p = posterize(img, 4.0);
    img = mix(p, vec3(0.04), edge * 0.9);
  } else if (uMode > 1.5) {
    img = kuwahara(uv, texel);
  } else if (uMode > 0.5) {
    img = sketch(uv, texel);
  }

  vec3 c = clamp(img, 0.0, 1.0);
  float luma = dot(c, LUMA);
  c = mix(vec3(luma), c, uSat);
  c = c * uColorMul + uColorAdd;
  c = pow(max(c, vec3(0.0)), vec3(1.0 / max(uGamma, 0.1)));
  c = c * (1.0 - uFade) + uFade;

  c += (hash(fc) - 0.5) * uGrain;

  vec2 q = uv - 0.5;
  c *= 1.0 - uVignette * dot(q, q) * 2.4;

  fragColor = vec4(clamp(mix(img, c, uStrength), 0.0, 1.0), 1.0);
}
