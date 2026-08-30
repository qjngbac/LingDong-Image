import 'dart:async';
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'working_image.dart';

/// AnimeGANv2 端侧推理引擎。
///
/// 模型已在 PC 上实测（test/verify_model.py）：float32，
/// 输入 [1,3,512,512] NCHW、取值 [-1,1]；输出同形。加载时仍按
/// 张量实际 shape 自适应，兼容 NHWC 布局的模型。
class AnimeEngine {
  AnimeEngine._();
  static final AnimeEngine instance = AnimeEngine._();

  IsolateInterpreter? _interpreter;
  int _c = 3;
  int _h = 512;
  int _w = 512;
  bool _nchw = true;

  bool loaded = false;
  String? error;
  Future<void>? _loading;

  /// 首次调用时后台加载模型；失败后重试会重新加载。
  Future<void> ensureLoaded() {
    if (loaded) return Future.value();
    _loading ??= _load();
    return _loading!;
  }

  Future<void> _load() async {
    try {
      final interpreter =
          await Interpreter.fromAsset('assets/models/anime_gan_v2.tflite');
      final shape = interpreter.getInputTensor(0).shape;
      if (shape.length == 4 && shape[1] == 3) {
        _c = shape[1];
        _h = shape[2];
        _w = shape[3];
        _nchw = true;
      } else if (shape.length == 4 && shape[3] == 3) {
        _c = shape[3];
        _h = shape[1];
        _w = shape[2];
        _nchw = false;
      } else {
        throw StateError('不支持的模型输入布局: $shape');
      }
      _interpreter = await IsolateInterpreter.create(address: interpreter.address);
      loaded = true;
    } catch (e) {
      error = e.toString();
      _loading = null; // 允许下次重试
      rethrow;
    }
  }

  /// 对整图做风格化，返回与原图同尺寸的原始输出（未做强度混合）。
  Future<WorkingImage> stylize(WorkingImage src) async {
    await ensureLoaded();
    final interpreter = _interpreter!;
    final n = _w * _h;
    final small = src.resize(_w, _h);

    final input = Float32List(_c * n);
    for (var i = 0; i < n; i++) {
      final r = small.rgb[i * 3] / 127.5 - 1.0;
      final g = small.rgb[i * 3 + 1] / 127.5 - 1.0;
      final b = small.rgb[i * 3 + 2] / 127.5 - 1.0;
      if (_nchw) {
        input[i] = r;
        input[n + i] = g;
        input[2 * n + i] = b;
      } else {
        input[i * 3] = r;
        input[i * 3 + 1] = g;
        input[i * 3 + 2] = b;
      }
    }

    final output = Float32List(_c * n);
    await interpreter.run(input.reshape([1, _c, _h, _w]),
        output.reshape([1, _c, _h, _w]));
    final outFlat = output.flatten<double>();

    final smallOut = Uint8List(n * 3);
    for (var i = 0; i < n; i++) {
      double r, g, b;
      if (_nchw) {
        r = outFlat[i];
        g = outFlat[n + i];
        b = outFlat[2 * n + i];
      } else {
        r = outFlat[i * 3];
        g = outFlat[i * 3 + 1];
        b = outFlat[i * 3 + 2];
      }
      smallOut[i * 3] = ((r + 1.0) * 127.5).round().clamp(0, 255);
      smallOut[i * 3 + 1] = ((g + 1.0) * 127.5).round().clamp(0, 255);
      smallOut[i * 3 + 2] = ((b + 1.0) * 127.5).round().clamp(0, 255);
    }

    final up = WorkingImage.resizeRgbBilinear(
        smallOut, _w, _h, src.width, src.height);
    return WorkingImage(rgb: up, width: src.width, height: src.height);
  }
}
