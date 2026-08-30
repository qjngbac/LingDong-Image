import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'style_inference_support.dart';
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

  _LoadedModel({
    required this.interpreter,
    required this.c,
    required this.h,
    required this.w,
    required this.nchw,
  });
}

/// 人像模型（fp32 NCHW 512，设备已验证）：沿用 tflite_flutter 的
/// IsolateInterpreter。
class _PortraitEngine {
  _PortraitEngine._();
  static final Map<String, Future<_LoadedModel>> _loading =
      <String, Future<_LoadedModel>>{};
  static final Map<String, _LoadedModel> _cache = <String, _LoadedModel>{};

  static Future<_LoadedModel> get() async {
    const key = 'portrait';
    final cached = _cache[key];
    if (cached != null) return cached;
    return _loading.putIfAbsent(key, () => _load());
  }

  static Future<_LoadedModel> _load() async {
    try {
      const style = AnimeStyle(
          'portrait', 'assets/models/anime_gan_v2.tflite', '人像动漫');
      // 人像模型带 XNNPack 已在实机验证（~17 秒）；v1.4.3 误删导致 40+ 秒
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
          interpreter: iso, c: c, h: h, w: w, nchw: nchw);
      _cache['portrait'] = model;
      return model;
    } catch (e) {
      _loading.remove('portrait');
      throw Exception('模型加载失败(portrait): $e');
    }
  }

  static Future<WorkingImage> stylize(WorkingImage src) async {
    final model = await get();
    final n = model.w * model.h;
    final small = src.resize(model.w, model.h);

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

    // 注意：reshape 返回的是嵌套副本，IsolateInterpreter 把结果写进副本，
    // 必须从副本读回。
    final outputNested =
        Float32List(model.c * n).reshape([1, model.c, model.h, model.w]);
    await model.interpreter.run(
        floats.reshape([1, model.c, model.h, model.w]), outputNested);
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
    return WorkingImage(rgb: smallOut, width: model.w, height: model.h);
  }
}

/// 风格模型推理请求（主线程 → 推理 isolate）。
class _StyleRequest {
  final int id;
  final Uint8List rgb256; // 已缩放到模型尺寸的 RGB 字节
  final String backend;

  _StyleRequest(this.id, this.rgb256, this.backend);
}

/// 风格模型专用推理 isolate。
///
/// 为什么不用 IsolateInterpreter：它会把 isolate 内部的异常整个吞掉
/// （runInference 抛错后 idle 状态永远不上报，主线程表现为无限等待），
/// 实机上表现为"推理超时(90秒)"，真实原因无从得知。自建通道把底层
/// 错误原样回传，出问题时界面显示真实原因。
class _StyleIsolate {
  Isolate? _isolate;
  SendPort? _toIsolate;
  ReceivePort? _port;
  int c = 3, h = 256, w = 256;
  bool nchw = false;
  final String backend;

  _StyleIsolate(this.backend);

  static Future<_StyleIsolate> spawn(
    Uint8List modelBytes, {
    required String backend,
    required bool xnnpack,
  }) async {
    final s = _StyleIsolate(backend);
    final ready = ReceivePort();
    final errors = ReceivePort();
    final isolate = await Isolate.spawn(
      _entry,
      [ready.sendPort, modelBytes, 4, xnnpack],
      onError: errors.sendPort,
    );
    s._isolate = isolate;
    errors.listen((e) {
      // isolate 崩溃：通知所有等待者
      for (final c in s._pending.values) {
        if (!c.isCompleted) c.completeError(Exception('推理 isolate 崩溃: $e'));
      }
      s._pending.clear();
    });

    final first = await ready.first.timeout(const Duration(seconds: 60),
        onTimeout: () {
      throw Exception('创建解释器超时（60 秒）');
    }) as Map;
    if (first['error'] != null) {
      throw Exception(first['error']);
    }
    s._toIsolate = first['port'] as SendPort;
    s.c = first['c'] as int;
    s.h = first['h'] as int;
    s.w = first['w'] as int;
    s.nchw = first['nchw'] as bool;

    final respPort = ReceivePort();
    s._port = respPort;
    s._toIsolate!.send({'respPort': respPort.sendPort});
    respPort.listen((msg) {
      final m = msg as Map;
      final completer = s._pending.remove(m['id']);
      if (completer == null) return;
      if (m['error'] != null) {
        completer.completeError(Exception(m['error']));
      } else {
        completer.complete(m['small'] as Uint8List);
      }
    });
    return s;
  }

  final Map<int, Completer<Uint8List>> _pending = <int, Completer<Uint8List>>{};
  int _reqId = 0;

  Future<Uint8List> run(Uint8List rgb256) {
    final id = _reqId++;
    final completer = Completer<Uint8List>();
    _pending[id] = completer;
    _toIsolate!.send(
        _StyleRequest(id, rgb256, backend)); // backend 字段仅调试用
    return completer.future;
  }

  void kill() {
    _isolate?.kill(priority: Isolate.immediate);
    _port?.close();
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(Exception('推理已被中止'));
    }
    _pending.clear();
  }

  /// isolate 入口：创建解释器、循环处理请求。
  /// 只依赖 tflite/typed_data，异常全部捕获回传主 isolate。
  static void _entry(List msg) {
    final mainPort = msg[0] as SendPort;
    final modelBytes = msg[1] as Uint8List;
    final threads = msg[2] as int;
    final xnnpack = msg[3] as bool;
    try {
      final options = InterpreterOptions()..threads = threads;
      if (xnnpack) options.addDelegate(XNNPackDelegate());
      final interpreter = Interpreter.fromBuffer(modelBytes, options: options);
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
        throw StateError('不支持的模型输入布局: $shape');
      }

      final port = ReceivePort();
      final responder = StyleInferenceResponder();
      final tensorShape = styleTensorShape(
        nchw: nchw,
        channels: c,
        height: h,
        width: w,
      );
      mainPort.send({
        'port': port.sendPort,
        'c': c,
        'h': h,
        'w': w,
        'nchw': nchw,
      });

      port.listen((raw) {
        // 第一条消息用于保存主 isolate 的响应端口，后续结果必须发往该端口。
        if (responder.acceptHandshake(raw)) return;
        if (raw is! _StyleRequest) return;
        final req = raw;
        final n = w * h;
        try {
          final floats = Float32List(c * n);
          for (var i = 0; i < n; i++) {
            final r = req.rgb256[i * 3] / 127.5 - 1.0;
            final g = req.rgb256[i * 3 + 1] / 127.5 - 1.0;
            final b = req.rgb256[i * 3 + 2] / 127.5 - 1.0;
            if (nchw) {
              floats[i] = r;
              floats[n + i] = g;
              floats[2 * n + i] = b;
            } else {
              floats[i * 3] = r;
              floats[i * 3 + 1] = g;
              floats[i * 3 + 2] = b;
            }
          }
          final outputNested = Float32List(c * n).reshape(tensorShape);
          interpreter.run(floats.reshape(tensorShape), outputNested);
          final outFlat = outputNested.flatten<double>();

          final smallOut = Uint8List(n * 3);
          for (var i = 0; i < n; i++) {
            double r, g, b;
            if (nchw) {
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
          responder.send({'id': req.id, 'small': smallOut});
        } catch (e) {
          responder.send({'id': req.id, 'error': e.toString()});
        }
      });
    } catch (e) {
      mainPort.send({'error': e.toString()});
    }
  }
}

/// AnimeGANv2 系列端侧推理引擎。
class AnimeEngine {
  AnimeEngine._();
  static final AnimeEngine instance = AnimeEngine._();

  static const _maxCached = 2;
  static const _runTimeout = Duration(seconds: 90);

  final Map<String, _LoadedModel> _portraitCache = <String, _LoadedModel>{};
  final Map<String, _StyleIsolate> _styleCache = <String, _StyleIsolate>{};
  final Map<String, Future<Object>> _loading = <String, Future<Object>>{};
  // XNNPack 在该风格上挂过/报过错 → 之后直接用普通 CPU，不再重试 XNNPack
  final Set<String> _xnnFailed = <String>{};

  String? lastBackend;
  int? lastDurationMs;

  bool get isReady => _portraitCache.isNotEmpty || _styleCache.isNotEmpty;

  /// 预热（首页后台调用）。
  Future<void> preload([String key = 'hayao']) => _get(key);

  Future<Object> _get(String key) {
    final cached = _portraitCache[key] ?? _styleCache[key];
    if (cached != null) return Future.value(cached);
    return _loading.putIfAbsent(key, () => _load(key));
  }

  Future<Object> _load(String key) async {
    final style = kAnimeStyles.firstWhere((s) => s.key == key);
    try {
      // 必须按 offset/length 精确切出模型字节：rootBundle 的底层 buffer
      // 可能带额外容量或偏移，整段取出会混入脏数据导致 invoke 挂起
      final data = await rootBundle.load(style.asset);
      final bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      // 快速完整性检查：TFLite 魔数
      if (bytes.length < 8 ||
          bytes[4] != 0x54 ||
          bytes[5] != 0x46 ||
          bytes[6] != 0x4c ||
          bytes[7] != 0x33) {
        throw Exception('模型文件损坏（TFL3 魔数缺失）');
      }
      if (key == 'portrait') {
        final model = await _PortraitEngine.get();
        lastBackend = 'XNNPACK-CPU×4';
        return model;
      }
      // 风格模型保持普通 CPU 优先；历史超时受通信与张量布局 bug 污染，
      // 修复并完成真机复验前不再据此判断 XNNPack 兼容性。
      Object? lastError;
      final candidates =
          _xnnFailed.contains(key) ? [false] : [false, true];
      for (final xnn in candidates) {
        _StyleIsolate? iso;
        try {
          iso = await _StyleIsolate.spawn(bytes,
              backend: xnn ? 'XNNPACK-CPU×4' : 'CPU×4', xnnpack: xnn);
          _styleCache[key] = iso;
          // 风格 isolate 缓存上限
          while (_styleCache.length >= _maxCached) {
            final oldest = _styleCache.keys.first;
            if (oldest == key) break;
            _styleCache.remove(oldest)?.kill();
          }
          return iso;
        } catch (e) {
          lastError = e;
          iso?.kill();
        }
      }
      throw Exception('$lastError');
    } catch (e) {
      _loading.remove(key);
      throw Exception('模型加载失败($key): $e');
    }
  }

  Future<WorkingImage> _runStyle(
    _StyleIsolate iso,
    WorkingImage src,
    String key,
  ) async {
    final small = src.resize(iso.w, iso.h);
    final sw = Stopwatch()..start();
    Uint8List smallOut;
    try {
      smallOut = await iso
          .run(small.rgb)
          .timeout(_runTimeout, onTimeout: () {
        throw Exception('推理超时（90 秒，${iso.backend}），已中止。');
      });
    } catch (e) {
      // 出错/超时：杀掉该实例（连带 isolate），下次重试重建；
      // XNNPack 后端失败则记录，之后直接走普通 CPU
      if (iso.backend.contains('XNNPACK')) _xnnFailed.add(key);
      _styleCache.remove(key);
      iso.kill();
      rethrow;
    }
    lastDurationMs = sw.elapsedMilliseconds;
    lastBackend = iso.backend;

    // 输出有效性校验：输入有内容但输出接近纯灰 → 模型/管线异常
    if (_byteStd(small.rgb) > 8 && _byteStd(smallOut) < 2) {
      throw Exception('模型输出异常，已中止本次生成');
    }
    return WorkingImage(rgb: smallOut, width: iso.w, height: iso.h);
  }

  static double _byteStd(Uint8List bytes) {
    double sum = 0, sum2 = 0;
    for (final v in bytes) {
      sum += v;
      sum2 += v * v;
    }
    final mean = sum / bytes.length;
    return math.sqrt(sum2 / bytes.length - mean * mean);
  }

  /// 对整图做风格化，返回模型原生分辨率小图（放大/混合由 GPU shader 做）。
  Future<WorkingImage> stylize(
    WorkingImage src, {
    required String styleKey,
  }) async {
    if (styleKey == 'portrait') {
      lastBackend = 'XNNPACK-CPU×4';
      return _PortraitEngine.stylize(src);
    }
    final handle = await _get(styleKey) as _StyleIsolate;
    return _runStyle(handle, src, styleKey);
  }
}
