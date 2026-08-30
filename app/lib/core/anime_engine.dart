import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'working_image.dart';

/// 推理分辨率档位。
const int kQualityFast = 256; // 快速（约 1/4 算力）
const int kQualityHd = 512; // 高清

/// 动漫化风格选项（key 对应引擎内部缓存）。
class AnimeStyle {
  final String key;
  final String asset;
  final String label;
  final bool supportsQuality; // 模型是否为动态分辨率（可切 256/512）

  const AnimeStyle(this.key, this.asset, this.label,
      {this.supportsQuality = false});
}

const kAnimeStyles = <AnimeStyle>[
  // 前三个适合风景/静物，最后一个人像效果最佳
  AnimeStyle('hayao', 'assets/models/anime_hayao.tflite', '宫崎骏',
      supportsQuality: true),
  AnimeStyle('shinkai', 'assets/models/anime_shinkai.tflite', '新海诚',
      supportsQuality: true),
  AnimeStyle('paprika', 'assets/models/anime_paprika.tflite', '油画浓彩',
      supportsQuality: true),
  AnimeStyle('portrait', 'assets/models/anime_gan_v2.tflite', '人像动漫'),
];

class _LoadedModel {
  final IsolateInterpreter interpreter;
  final int c;
  final int h;
  final int w;
  final bool nchw;
  final String backend;
  final bool dynamicShape;

  _LoadedModel({
    required this.interpreter,
    required this.c,
    required this.h,
    required this.w,
    required this.nchw,
    required this.backend,
    required this.dynamicShape,
  });
}

/// AnimeGANv2 系列端侧推理引擎，多风格按需加载。
///
/// 提速与稳定性（v1.2.1）：
/// - 只用 XNNPACK delegate + 4 线程 CPU（GPU delegate 在部分机型上会
///   死锁/输出异常，已移除）；
/// - 风格模型为动态分辨率（[1,-1,-1,3]），按 快速256 / 高清512 切换；
/// - 推理带 90 秒硬超时：超时释放该模型实例并明确报错，绝不无限转圈。
///
/// 模型事实：float16 权重、[-1,1]；anime_gan_v2 固定 NCHW [1,3,512,512]，
/// 其余三个为动态 NHWC。加载时按张量实际 shape 自适应。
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
  int? lastDurationMs; // 最近一次推理耗时（不含前后处理）

  bool get isReady => _cache.isNotEmpty;

  /// 预热（首页后台调用）。
  Future<void> preload([String key = 'hayao', int size = kQualityFast]) =>
      _get(key, size);

  static String _cacheKey(String key, int size) => '$key@$size';

  Future<_LoadedModel> _get(String key, int size) {
    final style = kAnimeStyles.firstWhere((s) => s.key == key);
    final resolved = style.supportsQuality ? size : kQualityHd;
    final ck = _cacheKey(key, resolved);
    final cached = _cache[ck];
    if (cached != null) return Future.value(cached);
    return _loading.putIfAbsent(ck, () => _load(style, resolved, ck));
  }

  Future<_LoadedModel> _load(AnimeStyle style, int size, String ck) async {
    try {
      final options = InterpreterOptions()
        ..threads = 4
        ..addDelegate(XNNPackDelegate());
      final interpreter =
          await Interpreter.fromAsset(style.asset, options: options);
      var shape = interpreter.getInputTensor(0).shape;
      var dynamicShape = shape.length == 4 && shape.sublist(0, 4).contains(-1);
      if (dynamicShape) {
        interpreter.resizeInputTensor(0, [1, size, size, 3]);
        interpreter.allocateTensors();
        shape = interpreter.getInputTensor(0).shape;
      }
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
        backend: 'XNNPACK-CPU×4',
        dynamicShape: dynamicShape,
      );
      final ok = await _sanityCheck(model);
      if (!ok) {
        model.interpreter.close();
        throw Exception('模型自检未通过');
      }
      _cache[ck] = model;
      while (_cache.length >= _maxCached) {
        final oldestKey = _cache.keys.first;
        if (oldestKey == ck) break;
        _cache.remove(oldestKey)?.interpreter.close();
      }
      return model;
    } catch (e) {
      _loading.remove(ck);
      throw Exception('模型加载失败(${style.label}): $e');
    }
  }

  /// 随机输入跑一遍：校验输出有限且非常数（历史遗留问题防线）。
  Future<bool> _sanityCheck(_LoadedModel model) async {
    try {
      final n = model.w * model.h;
      final rng = math.Random(42);
      final input = Float32List(model.c * n);
      for (var i = 0; i < input.length; i++) {
        input[i] = rng.nextDouble() * 2.0 - 1.0;
      }
      final output = Float32List(model.c * n);
      final outputNested = output.reshape([1, model.c, model.h, model.w]);
      await model.interpreter
          .run(input.reshape([1, model.c, model.h, model.w]), outputNested)
          .timeout(_runTimeout);
      final out = outputNested.flatten<double>();
      double sum = 0, sum2 = 0;
      for (final v in out) {
        if (v.isNaN || v.isInfinite) return false;
        sum += v;
        sum2 += v * v;
      }
      final mean = sum / out.length;
      final std = math.sqrt(sum2 / out.length - mean * mean);
      return std > 0.01;
    } catch (_) {
      return false;
    }
  }

  /// 对整图做风格化，返回模型原生分辨率的小图（放大/混合由 GPU shader 做）。
  Future<WorkingImage> stylize(
    WorkingImage src, {
    required String styleKey,
    int quality = kQualityFast,
  }) async {
    final sw = Stopwatch()..start();
    final model = await _get(styleKey, quality);
    final n = model.w * model.h;
    final small = src.resize(model.w, model.h);

    final input = Float32List(model.c * n);
    for (var i = 0; i < n; i++) {
      final r = small.rgb[i * 3] / 127.5 - 1.0;
      final g = small.rgb[i * 3 + 1] / 127.5 - 1.0;
      final b = small.rgb[i * 3 + 2] / 127.5 - 1.0;
      if (model.nchw) {
        input[i] = r;
        input[n + i] = g;
        input[2 * n + i] = b;
      } else {
        input[i * 3] = r;
        input[i * 3 + 1] = g;
        input[i * 3 + 2] = b;
      }
    }

    final output = Float32List(model.c * n);
    // 注意：reshape 返回的是嵌套副本，IsolateInterpreter 把结果写进这个副本，
    // 必须从副本读回（曾因读原始数组拿到全零 → 输出全灰）。
    final outputNested = output.reshape([1, model.c, model.h, model.w]);
    try {
      await model.interpreter
          .run(input.reshape([1, model.c, model.h, model.w]), outputNested)
          .timeout(_runTimeout);
    } on TimeoutException {
      // 释放卡住的实例（连带杀掉 isolate），下次重试重新加载
      _cache.remove(_cacheKey(styleKey, model.w));
      model.interpreter.close();
      throw Exception(
          '推理超时（$_runTimeout 秒级），已中止。设备性能不足或系统限制了后台运行。');
    }
    final outFlat = outputNested.flatten<double>();

    final smallOut = Uint8List(n * 3);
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

    lastDurationMs = sw.elapsedMilliseconds;
    lastBackend = model.backend;
    return WorkingImage(rgb: smallOut, width: model.w, height: model.h);
  }
}
