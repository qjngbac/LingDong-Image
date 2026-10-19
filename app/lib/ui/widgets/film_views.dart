import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../filters/film_presets.dart';

/// 在画布内按 BoxFit.contain 计算图片的目标矩形。
Rect fittedRect(Size canvas, Size image) {
  final scale = math.min(
    canvas.width / image.width,
    canvas.height / image.height,
  );
  final w = image.width * scale;
  final h = image.height * scale;
  return Rect.fromLTWH((canvas.width - w) / 2, (canvas.height - h) / 2, w, h);
}

Paint? filmPaintOrNull({
  required ui.FragmentProgram? program,
  required ui.Image image,
  ui.Image? anime,
  required Rect dst,
  required FilmPreset preset,
  required double strength,
  double animeStrength = 0.0,
}) {
  if (program == null) return null;
  if (preset.isNone && animeStrength <= 0) return null;
  return Paint()
    ..shader = buildFilmShader(
      program,
      image: image,
      anime: anime,
      dstSize: dst.size,
      dstOffset: dst.topLeft,
      preset: preset,
      strength: preset.isNone ? 0.0 : strength,
      animeStrength: animeStrength,
    );
}

/// 单视图：原图 + 动漫结果（GPU 混合/放大）+ 胶片效果，全部走 shader。
class FilmView extends StatelessWidget {
  final ui.FragmentProgram? program;
  final ui.Image image;
  final ui.Image? anime;
  final FilmPreset preset;
  final double strength;
  final double animeStrength;

  const FilmView({
    super.key,
    required this.program,
    required this.image,
    this.anime,
    required this.preset,
    required this.strength,
    required this.animeStrength,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _FilmPainter(
        program: program,
        image: image,
        anime: anime,
        preset: preset,
        strength: strength,
        animeStrength: animeStrength,
      ),
    );
  }
}

class _FilmPainter extends CustomPainter {
  final ui.FragmentProgram? program;
  final ui.Image image;
  final ui.Image? anime;
  final FilmPreset preset;
  final double strength;
  final double animeStrength;

  _FilmPainter({
    required this.program,
    required this.image,
    this.anime,
    required this.preset,
    required this.strength,
    required this.animeStrength,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final dst = fittedRect(
      size,
      Size(image.width.toDouble(), image.height.toDouble()),
    );
    final shaderPaint = filmPaintOrNull(
      program: program,
      image: image,
      anime: anime,
      dst: dst,
      preset: preset,
      strength: strength,
      animeStrength: animeStrength,
    );
    if (shaderPaint != null) {
      canvas.drawRect(dst, shaderPaint);
    } else {
      final src =
          Offset.zero & Size(image.width.toDouble(), image.height.toDouble());
      canvas.drawImageRect(image, src, dst, Paint());
    }
  }

  @override
  bool shouldRepaint(_FilmPainter old) =>
      old.image != image ||
      old.anime != anime ||
      old.preset != preset ||
      old.strength != strength ||
      old.animeStrength != animeStrength ||
      old.program != program;
}

/// 前后对比视图：左侧原图、右侧当前效果，可拖动分割线。
class CompareView extends StatelessWidget {
  final ui.FragmentProgram? program;
  final ui.Image image;
  final ui.Image? anime;
  final FilmPreset preset;
  final double strength;
  final double animeStrength;
  final double split; // 0..1
  final ValueChanged<double> onSplitChanged;

  const CompareView({
    super.key,
    required this.program,
    required this.image,
    this.anime,
    required this.preset,
    required this.strength,
    required this.animeStrength,
    required this.split,
    required this.onSplitChanged,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        void setSplitByDx(double dx) => onSplitChanged(
          ((dx / (width == 0 ? 1 : width)).clamp(0.05, 0.95)).toDouble(),
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) => setSplitByDx(d.localPosition.dx),
          onTapUp: (d) => setSplitByDx(d.localPosition.dx),
          child: CustomPaint(
            size: Size.infinite,
            painter: _ComparePainter(
              program: program,
              image: image,
              anime: anime,
              preset: preset,
              strength: strength,
              animeStrength: animeStrength,
              split: split,
            ),
          ),
        );
      },
    );
  }
}

class _ComparePainter extends CustomPainter {
  final ui.FragmentProgram? program;
  final ui.Image image;
  final ui.Image? anime;
  final FilmPreset preset;
  final double strength;
  final double animeStrength;
  final double split;

  _ComparePainter({
    required this.program,
    required this.image,
    this.anime,
    required this.preset,
    required this.strength,
    required this.animeStrength,
    required this.split,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final dst = fittedRect(
      size,
      Size(image.width.toDouble(), image.height.toDouble()),
    );
    final src =
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble());
    final splitX = dst.left + dst.width * split;

    // 左侧：纯原图
    canvas.save();
    canvas.clipRect(Offset.zero & Size(splitX, size.height));
    canvas.drawImageRect(image, src, dst, Paint());
    canvas.restore();

    // 右侧：当前效果（shader）。裁剪必须限制在图片矩形内，
    // 否则信箱区会按 CLAMP 边缘色拉出一条拖影。
    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(splitX, dst.top, math.max(splitX, size.width), dst.bottom),
    );
    final shaderPaint = filmPaintOrNull(
      program: program,
      image: image,
      anime: anime,
      dst: dst,
      preset: preset,
      strength: strength,
      animeStrength: animeStrength,
    );
    if (shaderPaint != null) {
      canvas.drawRect(dst, shaderPaint);
    } else {
      canvas.drawImageRect(image, src, dst, Paint());
    }
    canvas.restore();

    // 分割线与手柄
    canvas.drawLine(
      Offset(splitX, dst.top),
      Offset(splitX, dst.bottom),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 2,
    );
    canvas.drawCircle(
      Offset(splitX, dst.center.dy),
      14,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
    final icon = Icons.compare_arrows;
    final tp = TextPainter()
      ..text = TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          fontSize: 18,
          color: Colors.black87,
        ),
      )
      ..textDirection = TextDirection.ltr;
    tp.layout();
    tp.paint(
      canvas,
      Offset(splitX - tp.width / 2, dst.center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(_ComparePainter old) =>
      old.split != split ||
      old.image != image ||
      old.anime != anime ||
      old.preset != preset ||
      old.strength != strength ||
      old.animeStrength != animeStrength ||
      old.program != program;
}
