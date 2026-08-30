import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tflite_flutter/tflite_flutter.dart';

import 'working_image.dart';

/// 动漫化风格选项（key 对应引擎内部缓存）。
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
  final String backend; // gpu / xnnpack-cpu

  _LoadedModel({
    required this.interpreter,
    required this.c,
    required this.h,
    required this.w,
    required this.nchw,
    required this.backend,
  });
}

/// AnimeGANv2 系列端侧推理引擎，支持多风格模型按需加载。
///
/// 提速策略（按顺序尝试，加载后跑随机输入做输出有效性校验）：
/// 1. GPU delegate（部分芯片会输出全黑/异常，校验不过自动回退）
/// 2. XNNPACK delegate + 4 线程 CPU
///
/// 模型事实（test/convert_styles.py、test/verify_styles.py 已实测）：
/// float16 权重、[-1,1]；anime_gan_v2 为 NCHW [1,3,512,512]，
/// hayao/shinkai/paprika 为 NHWC [1,512,512,3]。加载时按张量实际
/// shape 自适应。stylize 返回模型原生分辨率的小图，放大与混合由
/// GPU shader 完成。
class AnimeEngine {
  AnimeEngine._();
  static final AnimeEngine instance = AnimeEngine._();

  static const _maxCached = 2;
  final Map<String, _LoadedModel> _cache = <String, _LoadedModel>{};
  final Map<String, Future<_LoadedModel>> _loading =
      <String, Future<_LoadedModel>>{};

  String? lastBackend; // 最近一次实际使用的后端（调试用）

  bool get isReady => _cache.isNotEmpty;

  /// 预热某个风格（首页后台调用）。
  Future<void> preload([String key = 'hayao']) => _get(key);

  Future<_LoadedModel> _get(String key) {
    final cached = _cache[key];
    if (cached != null) return Future.value(cached);
    return _loading.putIfAbsent(key, () => _load(key));
  }

  Future<_LoadedModel> _load(String key) async {
    final style = kAnimeStyles.firstWhere((s) => s.key == key);
    Object? lastError;
    for (final backend in ['gpu', 'xnnpack-cpu']) {
      try {
        final model = await _buildWithBackend(style, backend);
        final ok = await _sanityCheck(model);
        if (ok) {
          _cache[key] = model;
          _evict();
          lastBackend = model.backend;
          return model;
        }
        model.interpreter.close();
      } catch (e) {
        lastError = e;
      }
    }
    _loading.remove(key);
    throw Exception('模型加载失败($key): $lastError');
  }

  void _evict() {
    while (_cache.length >= _maxCached) {
      final oldest = _cache.remove(_cache.keys.first);
      if (oldest != null) oldest.interpreter.close();
    }
  }

  Future<_LoadedModel> _buildWithBackend(AnimeStyle style, String backend) async {
    final options = InterpreterOptions();
    if (backend == 'gpu') {
      options.addDelegate(GpuDelegateV2());
    } else {
      options
        ..threads = 4
        ..addDelegate(XNNPackDelegate());
    }
    final interpreter = await Interpreter.fromAsset(style.asset, options: options);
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
    return _LoadedModel(
      interpreter: iso,
      c: c,
      h: h,
      w: w,
      nchw: nchw,
      backend: backend,
    );
  }

  /// 随机输入跑一遍：GPU 在个别芯片上会静默输出全黑/常数，
  /// 这里用输出方差做有效性校验，不达标则回退下一后端。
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
      await model.interpreter.run(
          input.reshape([1, model.c, model.h, model.w]), outputNested);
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

  /// 对整图做风格化，返回模型原生分辨率（约 512）的结果小图。
  /// 放大与强度混合由 GPU shader 完成，这里不做缩放。
  Future<WorkingImage> stylize(
    WorkingImage src, {
    required String styleKey,
  }) async {
    final model = await _get(styleKey);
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
    await model.interpreter.run(
        input.reshape([1, model.c, model.h, model.w]), outputNested);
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

    return WorkingImage(
        rgb: smallOut, width: model.w, height: model.h);
  }
}
