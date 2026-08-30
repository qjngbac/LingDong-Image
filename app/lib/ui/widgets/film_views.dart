import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../filters/film_presets.dart';

/// 在画布内按 BoxFit.contain 计算图片的目标矩形。
Rect fittedRect(Size canvas, Size image) {
  final scale = (canvas.width / image.width).clamp(0.0, canvas.height / image.height);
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
    final dst = fittedRect(size, Size(image.width.toDouble(), image.height.toDouble()));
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
      final src = Offset.zero &
          Size(image.width.toDouble(), image.height.toDouble());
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
  final ui.Image before;
  final ui.Image after;
  final ui.Image? anime;
  final FilmPreset preset;
  final double strength;
  final double animeStrength;
  final double split; // 0..1
  final ValueChanged<double> onSplitChanged;

  const CompareView({
    super.key,
    required this.program,
    required this.before,
    required this.after,
    this.anime,
    required this.preset,
    required this.strength,
    required this.animeStrength,
    required this.split,
    required this.onSplitChanged,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) =>
          onSplitChanged((split + d.delta.dx / context.size!.width).clamp(0.05, 0.95)),
      onTapUp: (d) =>
          onSplitChanged((d.localPosition.dx / context.size!.width).clamp(0.05, 0.95)),
      child: CustomPaint(
        size: Size.infinite,
        painter: _ComparePainter(
          program: program,
          before: before,
          after: after,
          anime: anime,
          preset: preset,
          strength: strength,
          animeStrength: animeStrength,
          split: split,
        ),
      ),
    );
  }
}

class _ComparePainter extends CustomPainter {
  final ui.FragmentProgram? program;
  final ui.Image before;
  final ui.Image after;
  final ui.Image? anime;
  final FilmPreset preset;
  final double strength;
  final double animeStrength;
  final double split;

  _ComparePainter({
    required this.program,
    required this.before,
    required this.after,
    this.anime,
    required this.preset,
    required this.strength,
    required this.animeStrength,
    required this.split,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final dst = fittedRect(size, Size(after.width.toDouble(), after.height.toDouble()));
    final srcBefore = Offset.zero &
        Size(before.width.toDouble(), before.height.toDouble());
    final srcAfter =
        Offset.zero & Size(after.width.toDouble(), after.height.toDouble());

    final splitX = dst.left + dst.width * split;

    // 左侧：纯原图
    canvas.save();
    canvas.clipRect(Offset.zero & Size(splitX, size.height));
    canvas.drawImageRect(before, srcBefore, dst, Paint());
    canvas.restore();

    // 右侧：当前效果（shader）
    canvas.save();
    canvas.clipRect(
        Offset(splitX, 0) & Size(size.width - splitX, size.height));
    final shaderPaint = filmPaintOrNull(
      program: program,
      image: after,
      anime: anime,
      dst: dst,
      preset: preset,
      strength: strength,
      animeStrength: animeStrength,
    );
    if (shaderPaint != null) {
      canvas.drawRect(dst, shaderPaint);
    } else {
      canvas.drawImageRect(after, srcAfter, dst, Paint());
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
              fontFamily: icon.fontFamily, fontSize: 18, color: Colors.black87))
      ..textDirection = TextDirection.ltr;
    tp.layout();
    tp.paint(canvas, Offset(splitX - tp.width / 2, dst.center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(_ComparePainter old) =>
      old.split != split ||
      old.before != before ||
      old.after != after ||
      old.anime != anime ||
      old.preset != preset ||
      old.strength != strength ||
      old.animeStrength != animeStrength ||
      old.program != program;
}
