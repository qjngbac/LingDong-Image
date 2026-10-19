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

const _portraitStyleKey = 'portrait';

/// 从 assets 读出模型字节并做魔数预检。
Future<Uint8List> loadTfliteAsset(String asset) async {
  final bytes = bufferBytes(await rootBundle.load(asset));
  if (!hasTfliteMagic(bytes)) {
    throw FormatException('模型文件损坏（TFL3 魔数缺失）: $asset');
  }
  return bytes;
}

class _LoadedModel {
  final IsolateInterpreter interpreter;
  final int channels;
  final int height;
  final int width;
  final bool nchw;

  _LoadedModel({
    required this.interpreter,
    required this.channels,
    required this.height,
    required this.width,
    required this.nchw,
  });
}

/// 解析模型输入布局；只认 3 通道的 NCHW / NHWC 四维张量。
_LoadedLayout _readModelLayout(List<int> shape) {
  if (shape.length == 4 && shape[1] == 3) {
    return _LoadedLayout(
      channels: shape[1],
      height: shape[2],
      width: shape[3],
      nchw: true,
    );
  }
  if (shape.length == 4 && shape[3] == 3) {
    return _LoadedLayout(
      channels: shape[3],
      height: shape[1],
      width: shape[2],
      nchw: false,
    );
  }
  throw StateError('不支持的模型输入布局: $shape');
}

class _LoadedLayout {
  final int channels;
  final int height;
  final int width;
  final bool nchw;

  const _LoadedLayout({
    required this.channels,
    required this.height,
    required this.width,
    required this.nchw,
  });
}

/// 人像模型（fp32，设备已验证）：沿用 tflite_flutter 的 IsolateInterpreter。
class _PortraitEngine {
  _PortraitEngine._();

  static _LoadedModel? _model;
  static Future<_LoadedModel>? _pending;

  static Future<_LoadedModel> get() {
    final model = _model;
    if (model != null) return Future.value(model);
    return _pending ??= _load().whenComplete(() => _pending = null);
  }

  static Future<_LoadedModel> _load() async {
    final asset = kAnimeStyles
        .firstWhere((s) => s.key == _portraitStyleKey)
        .asset;
    Interpreter? interpreter;
    try {
      final bytes = await loadTfliteAsset(asset);
      // 人像模型带 XNNPack 已在实机验证（~17 秒）；v1.4.3 误删导致 40+ 秒
      final options = InterpreterOptions()
        ..threads = 4
        ..addDelegate(XNNPackDelegate());
      interpreter = Interpreter.fromBuffer(bytes, options: options);
      final layout = _readModelLayout(interpreter.getInputTensor(0).shape);
      final iso = await IsolateInterpreter.create(address: interpreter.address);
      final model = _LoadedModel(
        interpreter: iso,
        channels: layout.channels,
        height: layout.height,
        width: layout.width,
        nchw: layout.nchw,
      );
      _model = model;
      return model;
    } catch (e) {
      interpreter?.close();
      throw StateError('模型加载失败(portrait): $e');
    }
  }

  static Future<WorkingImage> stylize(WorkingImage src) async {
    final model = await get();
    final shape = styleTensorShape(
      nchw: model.nchw,
      channels: model.channels,
      height: model.height,
      width: model.width,
    );
    final small = src.resize(model.width, model.height);
    final input = styleInputFromRgb(
      small.rgb,
      channels: model.channels,
      height: model.height,
      width: model.width,
      nchw: model.nchw,
    );

    // 注意：reshape 返回的是嵌套副本，IsolateInterpreter 把结果写进副本，
    // 必须从副本读回。
    final outputNested = Float32List(
      model.channels * model.height * model.width,
    ).reshape(shape);
    await model.interpreter.run(input.reshape(shape), outputNested);

    final smallOut = styleOutputToRgb(
      outputNested.flatten<double>(),
      channels: model.channels,
      height: model.height,
      width: model.width,
      nchw: model.nchw,
    );
    return WorkingImage(
      rgb: smallOut,
      width: model.width,
      height: model.height,
    );
  }
}

/// 风格模型推理请求（主线程 → 推理 isolate）。
class _StyleRequest {
  final int id;
  final Uint8List rgb;

  _StyleRequest(this.id, this.rgb);
}

/// 风格模型专用推理 isolate。
///
/// 为什么不用 IsolateInterpreter：它会把 isolate 内部的异常整个吞掉
/// （runInference 抛错后 idle 状态永远不上报，主线程表现为无限等待），
/// 实机上表现为"推理超时(90秒)"，真实原因无从得知。自建通道把底层
/// 错误原样回传，出问题时界面显示真实原因。
class _StyleIsolate {
  static const _threads = 4;

  Isolate? _isolate;
  SendPort? _toIsolate;
  ReceivePort? _port;
  ReceivePort? _errors;
  final Map<int, Completer<Uint8List>> _pending = <int, Completer<Uint8List>>{};
  int _reqId = 0;

  int channels = 3, height = 256, width = 256;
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
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(_entry, [
        ready.sendPort,
        modelBytes,
        _threads,
        xnnpack,
      ], onError: errors.sendPort);
      s._isolate = isolate;
      s._errors = errors;
      errors.listen((e) => s._failAll(Exception('推理 isolate 崩溃: $e')));

      final first = await ready.first.timeout(
        const Duration(seconds: 60),
        onTimeout: () {
          throw TimeoutException('创建解释器超时（60 秒）');
        },
      );
      final info = first as Map;
      final error = info['error'];
      if (error != null) throw StateError('解释器创建失败: $error');
      s._toIsolate = info['port'] as SendPort;
      s.channels = info['c'] as int;
      s.height = info['h'] as int;
      s.width = info['w'] as int;
      s.nchw = info['nchw'] as bool;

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
    } catch (_) {
      ready.close();
      errors.close();
      isolate?.kill(priority: Isolate.immediate);
      s._isolate = null;
      rethrow;
    }
  }

  Future<Uint8List> run(Uint8List rgb) {
    final toIsolate = _toIsolate;
    if (toIsolate == null) {
      return Future.error(StateError('推理 isolate 不可用（$backend）'));
    }
    final id = _reqId++;
    final completer = Completer<Uint8List>();
    _pending[id] = completer;
    toIsolate.send(_StyleRequest(id, rgb));
    return completer.future;
  }

  void _failAll(Object error) {
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(error);
    }
    _pending.clear();
  }

  void kill() {
    final iso = _isolate;
    _isolate = null;
    _toIsolate = null;
    _port?.close();
    _port = null;
    _errors?.close();
    _errors = null;
    iso?.kill(priority: Isolate.immediate);
    _failAll(Exception('推理已被中止'));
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
      final layout = _readModelLayout(interpreter.getInputTensor(0).shape);

      final port = ReceivePort();
      final responder = StyleInferenceResponder();
      final shape = styleTensorShape(
        nchw: layout.nchw,
        channels: layout.channels,
        height: layout.height,
        width: layout.width,
      );
      mainPort.send({
        'port': port.sendPort,
        'c': layout.channels,
        'h': layout.height,
        'w': layout.width,
        'nchw': layout.nchw,
      });

      port.listen((raw) {
        // 第一条消息用于保存主 isolate 的响应端口，后续结果必须发往该端口。
        if (responder.acceptHandshake(raw)) return;
        if (raw is! _StyleRequest) return;
        try {
          final input = styleInputFromRgb(
            raw.rgb,
            channels: layout.channels,
            height: layout.height,
            width: layout.width,
            nchw: layout.nchw,
          );
          final outputNested = Float32List(
            layout.channels * layout.height * layout.width,
          ).reshape(shape);
          interpreter.run(input.reshape(shape), outputNested);
          final smallOut = styleOutputToRgb(
            outputNested.flatten<double>(),
            channels: layout.channels,
            height: layout.height,
            width: layout.width,
            nchw: layout.nchw,
          );
          responder.send({'id': raw.id, 'small': smallOut});
        } catch (e) {
          responder.send({'id': raw.id, 'error': e.toString()});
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

  // 插入序即 LRU 序：命中时重新插入，淘汰时取第一个。
  final Map<String, _StyleIsolate> _styleCache = <String, _StyleIsolate>{};
  final Map<String, Future<_StyleIsolate>> _loading =
      <String, Future<_StyleIsolate>>{};
  // XNNPack 在该风格上挂过/报过错 → 之后直接用普通 CPU，不再重试 XNNPack
  final Set<String> _xnnFailed = <String>{};

  String? lastBackend;
  int? lastDurationMs;

  /// 预热（首页后台调用）。
  Future<void> preload([String key = 'hayao']) async {
    if (key == _portraitStyleKey) {
      await _PortraitEngine.get();
      return;
    }
    await _getStyle(key);
  }

  Future<_StyleIsolate> _getStyle(String key) async {
    final cached = _styleCache.remove(key);
    if (cached != null) {
      _styleCache[key] = cached;
      return cached;
    }
    final pending = _loading[key];
    if (pending != null) return pending;
    // 成功后也必须清掉在途记录：否则缓存被驱逐后这里会一直返回已 kill 的实例，
    // 向已死 isolate 发消息是静默丢弃，表现为每次必 90 秒超时且无法恢复。
    late final Future<_StyleIsolate> future;
    future = _loadStyle(key).whenComplete(() {
      if (identical(_loading[key], future)) _loading.remove(key);
    });
    _loading[key] = future;
    return future;
  }

  Future<_StyleIsolate> _loadStyle(String key) async {
    final style = kAnimeStyles.firstWhere((s) => s.key == key);
    final bytes = await loadTfliteAsset(style.asset);
    // 风格模型保持普通 CPU 优先；历史超时受通信与张量布局 bug 污染，
    // 修复并完成真机复验前不再据此判断 XNNPack 兼容性。
    final candidates = _xnnFailed.contains(key)
        ? const [false]
        : const [false, true];
    Object? lastError;
    for (final xnn in candidates) {
      _StyleIsolate? iso;
      try {
        iso = await _StyleIsolate.spawn(
          bytes,
          backend: xnn ? 'XNNPACK-CPU×4' : 'CPU×4',
          xnnpack: xnn,
        );
        _styleCache[key] = iso;
        _evictOverflow(keep: key);
        return iso;
      } catch (e) {
        lastError = e;
        iso?.kill();
      }
    }
    throw StateError('模型加载失败($key): $lastError');
  }

  void _evictOverflow({required String keep}) {
    while (_styleCache.length > _maxCached) {
      final oldest = _styleCache.keys.firstWhere((k) => k != keep);
      _styleCache.remove(oldest)?.kill();
    }
  }

  Future<WorkingImage> _runStyle(
    _StyleIsolate iso,
    WorkingImage src,
    String key,
  ) async {
    final small = src.resize(iso.width, iso.height);
    final sw = Stopwatch()..start();
    Uint8List smallOut;
    try {
      smallOut = await iso
          .run(small.rgb)
          .timeout(
            _runTimeout,
            onTimeout: () {
              throw Exception('推理超时（90 秒，${iso.backend}），已中止。');
            },
          );
    } catch (e) {
      // 出错/超时：杀掉该实例（连带 isolate），下次重试重建；
      // XNNPack 后端失败则记录，之后直接走普通 CPU。
      // 只有缓存里仍是这个实例时才移除，避免误删并发重建出的新实例。
      if (iso.backend.contains('XNNPACK')) _xnnFailed.add(key);
      if (identical(_styleCache[key], iso)) _styleCache.remove(key);
      iso.kill();
      rethrow;
    }
    lastDurationMs = sw.elapsedMilliseconds;
    lastBackend = iso.backend;

    // 输出有效性校验：输入有内容但输出接近纯灰 → 模型/管线异常
    if (_byteStd(small.rgb) > 8 && _byteStd(smallOut) < 2) {
      throw Exception('模型输出异常，已中止本次生成');
    }
    return WorkingImage(rgb: smallOut, width: iso.width, height: iso.height);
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
    if (styleKey == _portraitStyleKey) {
      final result = await _PortraitEngine.stylize(src);
      lastBackend = 'XNNPACK-CPU×4';
      return result;
    }
    final iso = await _getStyle(styleKey);
    return _runStyle(iso, src, styleKey);
  }
}
