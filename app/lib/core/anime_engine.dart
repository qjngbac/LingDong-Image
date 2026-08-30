import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'working_image.dart';

/// 动漫化风格选项。
class AnimeStyle {
  final String key;
  final String asset;
  final String label;

  const AnimeStyle(this.key, this.asset, this.label);
}

const kAnimeStyles = <AnimeStyle>[
  // 前三个适合风景/静物，最后一个人像效果最佳
  AnimeStyle('hayao', 'assets/models/anime_hayao.tflite', '宫崎骏'),
  AnimeStyle('shinkai', 'assets/models/anime_shinkai.tflite', '新海诚'),
  AnimeStyle('paprika', 'assets/models/anime_paprika.tflite', '油画浓彩'),
  AnimeStyle('portrait', 'assets/models/anime_gan_v2.tflite', '人像动漫'),
];

class _LoadedModel {
  final IsolateInterpreter interpreter;
  final int c;
  final int h;
  final int w;
  final bool nchw;
  final bool quantized; // int8/uint8 量化模型：输入输出均为 uint8 图像字节

  _LoadedModel({
    required this.interpreter,
    required this.c,
    required this.h,
    required this.w,
    required this.nchw,
    required this.quantized,
  });
}

/// AnimeGANv2 系列端侧推理引擎，多风格按需加载。
///
/// 重要约束（v1.2.2 实机教训）：XNNPack delegate **不支持动态形状模型**
/// （报 "Unable to create interpreter"），所有模型必须是固定输入尺寸。
/// 当前全部为 512×512 float16：anime_gan_v2 为 NCHW [1,3,512,512]，
/// 其余为 NHWC [1,512,512,3]，归一化 [-1,1]，加载时按 shape 自适应。
///
/// 推理带 90 秒硬超时：超时释放实例并明确报错，绝不无限转圈。
/// stylize 返回模型原生分辨率小图，放大与混合由 GPU shader 完成。
class AnimeEngine {
  AnimeEngine._();
  static final AnimeEngine instance = AnimeEngine._();

  static const _maxCached = 2;
  static const _runTimeout = Duration(seconds: 90);

  final Map<String, _LoadedModel> _cache = <String, _LoadedModel>{};
  final Map<String, Future<_LoadedModel>> _loading =
      <String, Future<_LoadedModel>>{};

  String? lastBackend; // 最近一次推理后端
  int? lastDurationMs; // 最近一次推理耗时

  bool get isReady => _cache.isNotEmpty;

  /// 预热（首页后台调用）。
  Future<void> preload([String key = 'hayao']) => _get(key);

  Future<_LoadedModel> _get(String key) {
    final cached = _cache[key];
    if (cached != null) return Future.value(cached);
    return _loading.putIfAbsent(key, () => _load(key));
  }

  Future<_LoadedModel> _load(String key) async {
    try {
      final style = kAnimeStyles.firstWhere((s) => s.key == key);
      final options = InterpreterOptions()
        ..threads = 4
        ..addDelegate(XNNPackDelegate());
      final interpreter =
          await Interpreter.fromAsset(style.asset, options: options);
      final shape = interpreter.getInputTensor(0).shape;
      int c, h, w;
      bool nchw;
      if (shape.length == 4 && shape[1] == 3) {
        c = shape[1];
        h = shape[2];
        w = shape[3];
        nchw = true;
      } else if (shape.length == 4 && shape[3] == 3) {
        c = shape[3];
        h = shape[1];
        w = shape[2];
        nchw = false;
      } else {
        interpreter.close();
        throw StateError('不支持的模型输入布局: $shape');
      }
      final iso = await IsolateInterpreter.create(address: interpreter.address);
      final model = _LoadedModel(
          interpreter: iso,
          c: c,
          h: h,
          w: w,
          nchw: nchw,
          quantized:
              interpreter.getInputTensor(0).type == TensorType.uint8);
      final ok = await _sanityCheck(model);
      if (!ok) {
        model.interpreter.close();
        throw Exception('模型自检未通过');
      }
      _cache[key] = model;
      while (_cache.length >= _maxCached) {
        final oldestKey = _cache.keys.first;
        if (oldestKey == key) break;
        _cache.remove(oldestKey)?.interpreter.close();
      }
      return model;
    } catch (e) {
      _loading.remove(key);
      throw Exception('模型加载失败($key): $e');
    }
  }

  /// 随机输入跑一遍：校验输出有限且非常数（历史遗留问题防线）。
  Future<bool> _sanityCheck(_LoadedModel model) async {
    try {
      final n = model.w * model.h;
      final rng = math.Random(42);
      final Object input;
      if (model.quantized) {
        // 量化模型：uint8 图像字节直接喂入
        final bytes = Uint8List(model.c * n);
        for (var i = 0; i < bytes.length; i++) {
          bytes[i] = rng.nextInt(256);
        }
        input = bytes.reshape([1, model.c, model.h, model.w]);
      } else {
        final floats = Float32List(model.c * n);
        for (var i = 0; i < floats.length; i++) {
          floats[i] = rng.nextDouble() * 2.0 - 1.0;
        }
        input = floats.reshape([1, model.c, model.h, model.w]);
      }
      final Object outputNested = model.quantized
          ? Uint8List(model.c * n).reshape([1, model.c, model.h, model.w])
          : List<double>.filled(model.c * n, 0.0)
              .reshape([1, model.c, model.h, model.w]);
      await model.interpreter.run(input, outputNested).timeout(_runTimeout);
      final List<num> out = model.quantized
          ? (outputNested as List).flatten<int>()
          : (outputNested as List).flatten<double>();
      double sum = 0, sum2 = 0;
      for (final v in out) {
        if (v.isNaN || v.isInfinite) return false;
        sum += v;
        sum2 += v * v;
      }
      final mean = sum / out.length;
      final std = math.sqrt(sum2 / out.length - mean * mean);
      // 量化模型用字节空间判断（阈值 ~2 字节 ≈ 0.016 浮点）
      return std > (model.quantized ? 2.0 : 0.01);
    } catch (_) {
      return false;
    }
  }

  /// 对整图做风格化，返回模型原生分辨率小图（放大/混合由 GPU shader 做）。
  Future<WorkingImage> stylize(
    WorkingImage src, {
    required String styleKey,
  }) async {
    final sw = Stopwatch()..start();
    final model = await _get(styleKey);
    final n = model.w * model.h;
    final small = src.resize(model.w, model.h);

    final Object input;
    if (model.quantized) {
      // 量化模型：[-1,1] 已在训练期编码进 uint8 量化参数，直接喂图像字节
      input = small.rgb.reshape([1, model.c, model.h, model.w]);
    } else {
      // fp32 模型：按张量布局打包（人像为 NCHW 平面存储，风格为 NHWC 交错）
      final floats = Float32List(model.c * n);
      for (var i = 0; i < n; i++) {
        final r = small.rgb[i * 3] / 127.5 - 1.0;
        final g = small.rgb[i * 3 + 1] / 127.5 - 1.0;
        final b = small.rgb[i * 3 + 2] / 127.5 - 1.0;
        if (model.nchw) {
          floats[i] = r;
          floats[n + i] = g;
          floats[2 * n + i] = b;
        } else {
          floats[i * 3] = r;
          floats[i * 3 + 1] = g;
          floats[i * 3 + 2] = b;
        }
      }
      input = floats.reshape([1, model.c, model.h, model.w]);
    }

    final List outputNested = model.quantized
        ? Uint8List(model.c * n).reshape([1, model.c, model.h, model.w])
        : Float32List(model.c * n).reshape([1, model.c, model.h, model.w]);
    try {
      await model.interpreter.run(input, outputNested).timeout(_runTimeout);
    } on TimeoutException {
      // 释放卡住的实例（连带杀掉 isolate），下次重试重新加载
      _cache.remove(styleKey);
      model.interpreter.close();
      throw Exception(
          '推理超时（90 秒），已中止。设备性能不足或系统限制了后台运行。');
    }

    final smallOut = Uint8List(n * 3);
    if (model.quantized) {
      // uint8 输出即近似像素值（量化零点 128/scale 2^-7，直接取字节）
      final bytes = outputNested.flatten<int>();
      for (var i = 0; i < bytes.length; i++) {
        smallOut[i] = bytes[i].clamp(0, 255);
      }
    } else {
      final outFlat = outputNested.flatten<double>();
      for (var i = 0; i < n; i++) {
        double r, g, b;
        if (model.nchw) {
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
    }

    lastDurationMs = sw.elapsedMilliseconds;
    lastBackend = 'XNNPACK-CPU×4';
    return WorkingImage(rgb: smallOut, width: model.w, height: model.h);
  }
}
