import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import '../filters/film_presets.dart';

export 'dart:typed_data' show Uint8List;

/// 用 film.frag 在全分辨率下渲染最终效果并编码。
/// 原图与动漫结果（模型小图）都交给 GPU 做放大、混合和滤镜。
class FinalRenderer {
  /// [anime] 为 null 或 [animeStrength] 为 0 时不启用动漫层。
  static Future<Uint8List> render({
    required ui.FragmentProgram program,
    required ui.Image original,
    ui.Image? anime,
    required int width,
    required int height,
    required FilmPreset preset,
    required double animeStrength,
    required double filmStrength,
    bool png = false,
    int jpegQuality = 92,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final size = ui.Size(width.toDouble(), height.toDouble());
    final paint = ui.Paint()
      ..shader = buildFilmShader(
        program,
        image: original,
        anime: anime,
        dstSize: size,
        dstOffset: ui.Offset.zero,
        preset: preset,
        strength: filmStrength,
        animeStrength: animeStrength,
      );
    canvas.drawRect(ui.Offset.zero & size, paint);
    final picture = recorder.endRecording();
    final rendered = await picture.toImage(width, height);
    picture.dispose();
    final data = await rendered.toByteData(format: ui.ImageByteFormat.rawRgba);
    rendered.dispose();
    if (data == null) throw Exception('渲染结果读取失败');
    final rgba = data.buffer.asUint8List();
    final image = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    if (png) {
      return Uint8List.fromList(img.encodePng(image));
    }
    return Uint8List.fromList(img.encodeJpg(image, quality: jpegQuality));
  }
}
