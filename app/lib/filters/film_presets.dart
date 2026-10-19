import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 胶片/艺术效果预设，参数喂给 shaders/film.frag。
class FilmPreset {
  final String name;
  final int mode; // 0=常规胶片 1=素描线稿 2=水彩 3=漫画 4=版画 5=蓝晒
  final List<double> colorMul;
  final List<double> colorAdd;
  final double gamma;
  final double fade;
  final double grain;
  final double vignette;
  final double sat;
  final bool isNone;

  const FilmPreset({
    required this.name,
    this.mode = 0,
    this.colorMul = const [1, 1, 1],
    this.colorAdd = const [0, 0, 0],
    this.gamma = 1.0,
    this.fade = 0.0,
    this.grain = 0.0,
    this.vignette = 0.0,
    this.sat = 1.0,
    this.isNone = false,
  });
}

const kFilmPresets = <FilmPreset>[
  FilmPreset(name: '原片', isNone: true),
  FilmPreset(
    name: '柯达暖调',
    colorMul: [1.07, 1.00, 0.90],
    colorAdd: [0.03, 0.01, -0.01],
    gamma: 1.03,
    fade: 0.02,
    grain: 0.05,
    vignette: 0.35,
    sat: 1.05,
  ),
  FilmPreset(
    name: '褪色旧照',
    colorMul: [0.97, 0.99, 1.03],
    colorAdd: [0.06, 0.05, 0.04],
    gamma: 0.92,
    fade: 0.12,
    grain: 0.09,
    vignette: 0.45,
    sat: 0.85,
  ),
  FilmPreset(
    name: '黑白胶片',
    colorAdd: [0.02, 0.02, 0.02],
    gamma: 0.95,
    fade: 0.06,
    grain: 0.11,
    vignette: 0.50,
    sat: 0.0,
  ),
  FilmPreset(
    name: '青橙电影',
    colorMul: [1.06, 0.98, 1.05],
    colorAdd: [-0.02, 0.00, 0.04],
    gamma: 1.00,
    fade: 0.04,
    grain: 0.05,
    vignette: 0.55,
    sat: 1.10,
  ),
  FilmPreset(
    name: '蓝调夜景',
    colorMul: [0.92, 0.98, 1.10],
    colorAdd: [0.00, 0.01, 0.06],
    gamma: 0.96,
    fade: 0.05,
    grain: 0.06,
    vignette: 0.50,
    sat: 0.90,
  ),
  FilmPreset(name: '素描线稿', mode: 1, grain: 0.02),
  FilmPreset(
    name: '水彩',
    mode: 2,
    colorMul: [1.02, 1.00, 1.00],
    sat: 1.12,
    fade: 0.02,
    vignette: 0.20,
  ),
  FilmPreset(
    name: '油画厚涂',
    mode: 2,
    colorMul: [1.03, 1.00, 1.00],
    sat: 1.35,
    gamma: 0.94,
    fade: 0.02,
    vignette: 0.30,
    grain: 0.03,
  ),
  FilmPreset(
    name: '漫画',
    mode: 3,
    sat: 1.35,
    gamma: 0.92,
    grain: 0.03,
    vignette: 0.25,
  ),
  FilmPreset(name: '版画', mode: 4, sat: 0.15, grain: 0.06, vignette: 0.30),
  FilmPreset(name: '蓝晒', mode: 5, grain: 0.04, vignette: 0.35),
];

/// shaders/film.frag 中 uniform float 的槽位（按声明顺序）。
/// 改 .frag 里 uniform 的顺序必须同步这里，否则参数会静默错位。
abstract final class FilmShaderSlots {
  static const size = 0; // vec2 → 0,1
  static const offset = 2; // vec2 → 2,3
  static const animeStrength = 4;
  static const mode = 5;
  static const strength = 6;
  static const colorMul = 7; // vec3 → 7,8,9
  static const colorAdd = 10; // vec3 → 10,11,12
  static const gamma = 13;
  static const fade = 14;
  static const grain = 15;
  static const vignette = 16;
  static const sat = 17;
  static const seed = 18;
}

/// 全局加载一次 fragment program；失败后允许下一个页面重试。
class FilmShaderHost {
  static Future<ui.FragmentProgram>? _pending;

  static Future<ui.FragmentProgram> get program => _pending ??=
      ui.FragmentProgram.fromAsset('shaders/film.frag').catchError((Object e) {
        _pending = null;
        throw e;
      });
}

ui.FragmentShader buildFilmShader(
  ui.FragmentProgram program, {
  required ui.Image image,
  ui.Image? anime,
  required Size dstSize,
  required Offset dstOffset,
  required FilmPreset preset,
  required double strength,
  double animeStrength = 0.0,
  double seed = 7.0,
}) {
  assert(preset.colorMul.length == 3 && preset.colorAdd.length == 3);
  final shader = program.fragmentShader();
  shader
    ..setFloat(FilmShaderSlots.size, dstSize.width)
    ..setFloat(FilmShaderSlots.size + 1, dstSize.height)
    ..setFloat(FilmShaderSlots.offset, dstOffset.dx)
    ..setFloat(FilmShaderSlots.offset + 1, dstOffset.dy)
    ..setFloat(FilmShaderSlots.animeStrength, animeStrength)
    ..setFloat(FilmShaderSlots.mode, preset.mode.toDouble())
    ..setFloat(FilmShaderSlots.strength, strength)
    ..setFloat(FilmShaderSlots.colorMul, preset.colorMul[0])
    ..setFloat(FilmShaderSlots.colorMul + 1, preset.colorMul[1])
    ..setFloat(FilmShaderSlots.colorMul + 2, preset.colorMul[2])
    ..setFloat(FilmShaderSlots.colorAdd, preset.colorAdd[0])
    ..setFloat(FilmShaderSlots.colorAdd + 1, preset.colorAdd[1])
    ..setFloat(FilmShaderSlots.colorAdd + 2, preset.colorAdd[2])
    ..setFloat(FilmShaderSlots.gamma, preset.gamma)
    ..setFloat(FilmShaderSlots.fade, preset.fade)
    ..setFloat(FilmShaderSlots.grain, preset.grain)
    ..setFloat(FilmShaderSlots.vignette, preset.vignette)
    ..setFloat(FilmShaderSlots.sat, preset.sat)
    ..setFloat(FilmShaderSlots.seed, seed)
    ..setImageSampler(0, image)
    ..setImageSampler(1, anime ?? image);
  return shader;
}
