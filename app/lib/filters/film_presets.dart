import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 胶片滤镜预设，参数喂给 shaders/film.frag。
class FilmPreset {
  final String name;
  final List<double> colorMul;
  final List<double> colorAdd;
  final double gamma;
  final double fade;
  final double grain;
  final double vignette;
  final double sat;

  const FilmPreset({
    required this.name,
    this.colorMul = const [1, 1, 1],
    this.colorAdd = const [0, 0, 0],
    this.gamma = 1.0,
    this.fade = 0.0,
    this.grain = 0.0,
    this.vignette = 0.0,
    this.sat = 1.0,
  });

  bool get isNone => identical(this, kFilmPresets[0]);
}

const kFilmPresets = <FilmPreset>[
  FilmPreset(name: '原片'),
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
];

/// shaders/film.frag 中 uniform float 的槽位（按声明顺序）。
abstract final class FilmShaderSlots {
  static const size = 0; // vec2 → 0,1
  static const offset = 2; // vec2 → 2,3
  static const strength = 4;
  static const colorMul = 5; // vec3 → 5,6,7
  static const colorAdd = 8; // vec3 → 8,9,10
  static const gamma = 11;
  static const fade = 12;
  static const grain = 13;
  static const vignette = 14;
  static const sat = 15;
  static const seed = 16;
}

/// 全局加载一次 fragment program。
class FilmShaderHost {
  static final Future<ui.FragmentProgram> program =
      ui.FragmentProgram.fromAsset('shaders/film.frag');
}

ui.FragmentShader buildFilmShader(
  ui.FragmentProgram program, {
  required ui.Image image,
  required Size dstSize,
  required Offset dstOffset,
  required FilmPreset preset,
  required double strength,
  double seed = 7.0,
}) {
  final shader = program.fragmentShader();
  shader
    ..setFloat(FilmShaderSlots.size, dstSize.width)
    ..setFloat(FilmShaderSlots.size + 1, dstSize.height)
    ..setFloat(FilmShaderSlots.offset, dstOffset.dx)
    ..setFloat(FilmShaderSlots.offset + 1, dstOffset.dy)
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
    ..setImageSampler(0, image);
  return shader;
}
