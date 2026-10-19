import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'style_inference_support.dart';

/// 应用内通用的 RGB 图像数据，处理管线上下传递都用它。
class WorkingImage {
  final Uint8List rgb; // RGB888 打平数据，长度 = width * height * 3
  final int width;
  final int height;

  WorkingImage({required this.rgb, required this.width, required this.height})
    : assert(
        rgb.length == width * height * 3,
        '像素数据长度与尺寸不符: ${rgb.length} != ${width * height * 3}',
      );

  /// 从文件解码，长边超过 [maxSide] 时等比降采样（控制内存与推理耗时）。
  /// 优先走系统原生解码器（省内存且自动处理 EXIF 方向），失败再用纯 Dart 解码。
  static Future<WorkingImage> fromFile(
    String path, {
    int maxSide = 1600,
  }) async {
    final bytes = await File(path).readAsBytes();
    try {
      final native = await _decodeNative(bytes, maxSide);
      if (native != null) return native;
    } catch (_) {
      // 落到下方兜底
    }
    var image = img.decodeImage(bytes);
    if (image == null) {
      throw const FormatException('无法解码该图片文件');
    }
    if (math.max(image.width, image.height) > maxSide) {
      final scale = maxSide / math.max(image.width, image.height);
      image = img.copyResize(
        image,
        width: (image.width * scale).round(),
        height: (image.height * scale).round(),
        interpolation: img.Interpolation.average,
      );
    }
    return WorkingImage(
      rgb: image.getBytes(order: img.ChannelOrder.rgb),
      width: image.width,
      height: image.height,
    );
  }

  /// 用 Flutter 原生 codec 解码（EXIF 方向已处理）。
  static Future<WorkingImage?> _decodeNative(
    Uint8List bytes,
    int maxSide,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final iw = descriptor.width;
      final ih = descriptor.height;
      int tw = iw, th = ih;
      if (math.max(iw, ih) > maxSide) {
        final scale = maxSide / math.max(iw, ih);
        tw = (iw * scale).round();
        th = (ih * scale).round();
      }
      codec = await descriptor.instantiateCodec(
        targetWidth: tw,
        targetHeight: th,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      if (data == null) return null;
      return WorkingImage(
        rgb: rgbaToRgb(bufferBytes(data)),
        width: tw,
        height: th,
      );
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  /// RGBA8888 → RGB888。
  static Uint8List rgbaToRgb(Uint8List rgba) {
    final out = Uint8List(rgba.length ~/ 4 * 3);
    for (var i = 0, j = 0; i < out.length; i += 3, j += 4) {
      out[i] = rgba[j];
      out[i + 1] = rgba[j + 1];
      out[i + 2] = rgba[j + 2];
    }
    return out;
  }

  Uint8List get rgba {
    final out = Uint8List(width * height * 4);
    for (var i = 0, j = 0; i < rgb.length; i += 3, j += 4) {
      out[j] = rgb[i];
      out[j + 1] = rgb[i + 1];
      out[j + 2] = rgb[i + 2];
      out[j + 3] = 255;
    }
    return out;
  }

  Future<ui.Image> toUiImage() async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  }

  Future<Uint8List> encodeJpeg({int quality = 92}) =>
      encodeRgba(rgba, width, height, quality: quality);

  WorkingImage resize(int dw, int dh) => WorkingImage(
    rgb: resizeRgbBilinear(rgb, width, height, dw, dh),
    width: dw,
    height: dh,
  );

  /// RGB888 数据的双线性缩放。
  static Uint8List resizeRgbBilinear(
    Uint8List src,
    int sw,
    int sh,
    int dw,
    int dh,
  ) {
    final out = Uint8List(dw * dh * 3);
    final rx = sw / dw;
    final ry = sh / dh;
    for (var y = 0; y < dh; y++) {
      final fy = (y + 0.5) * ry - 0.5;
      final y0 = fy.floor().clamp(0, sh - 1);
      final y1 = (y0 + 1).clamp(0, sh - 1);
      final ty = (fy - y0).clamp(0.0, 1.0);
      for (var x = 0; x < dw; x++) {
        final fx = (x + 0.5) * rx - 0.5;
        final x0 = fx.floor().clamp(0, sw - 1);
        final x1 = (x0 + 1).clamp(0, sw - 1);
        final tx = (fx - x0).clamp(0.0, 1.0);
        final di = (y * dw + x) * 3;
        final i00 = (y0 * sw + x0) * 3;
        final i10 = (y0 * sw + x1) * 3;
        final i01 = (y1 * sw + x0) * 3;
        final i11 = (y1 * sw + x1) * 3;
        for (var c = 0; c < 3; c++) {
          final p00 = src[i00 + c].toDouble();
          final p10 = src[i10 + c].toDouble();
          final p01 = src[i01 + c].toDouble();
          final p11 = src[i11 + c].toDouble();
          final top = p00 + (p10 - p00) * tx;
          final bottom = p01 + (p11 - p01) * tx;
          out[di + c] = (top + (bottom - top) * ty).round().clamp(0, 255);
        }
      }
    }
    return out;
  }

  /// 逐像素线性混合：result = a * (1 - t) + b * t。
  static WorkingImage blend(WorkingImage a, WorkingImage b, double t) {
    assert(a.width == b.width && a.height == b.height);
    final out = Uint8List(a.rgb.length);
    for (var i = 0; i < out.length; i++) {
      out[i] = (a.rgb[i] * (1 - t) + b.rgb[i] * t).round().clamp(0, 255);
    }
    return WorkingImage(rgb: out, width: a.width, height: a.height);
  }
}

/// RGBA → JPEG/PNG。编码是纯 Dart 的 CPU 重活，放后台 isolate，
/// 否则全分辨率导出会长时间卡住 UI 线程。
Future<Uint8List> encodeRgba(
  Uint8List rgba,
  int width,
  int height, {
  bool png = false,
  int quality = 92,
}) => Isolate.run(() {
  // 视图类型的 Uint8List 其 .buffer 可能更大或带偏移，直接交给 image 包
  // 会读到错误区间；收到 isolate 后按需规整成独立缓冲。
  final bytes =
      rgba.offsetInBytes == 0 && rgba.buffer.lengthInBytes == rgba.length
      ? rgba
      : Uint8List.fromList(rgba);
  final image = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: bytes.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return png ? img.encodePng(image) : img.encodeJpg(image, quality: quality);
});
