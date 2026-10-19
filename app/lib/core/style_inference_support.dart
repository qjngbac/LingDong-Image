import 'dart:isolate';
import 'dart:typed_data';

/// 保存主 isolate 的响应端口，确保工作 isolate 不会把结果发回自己的请求队列。
class StyleInferenceResponder {
  SendPort? _responsePort;

  bool acceptHandshake(Object? message) {
    if (message is! Map || message['respPort'] is! SendPort) return false;
    _responsePort = message['respPort'] as SendPort;
    return true;
  }

  void send(Map<String, Object?> response) {
    final responsePort = _responsePort;
    if (responsePort == null) {
      throw StateError('风格推理响应端口尚未握手');
    }
    responsePort.send(response);
  }
}

/// 返回与模型布局一致的四维张量形状。
List<int> styleTensorShape({
  required bool nchw,
  required int channels,
  required int height,
  required int width,
}) => nchw ? [1, channels, height, width] : [1, height, width, channels];

/// RGB888 → 模型输入张量数据，归一化区间 [-1, 1]。
/// 人像与风格两条推理路径必须共用这里，否则布局分支会各自漂移。
Float32List styleInputFromRgb(
  Uint8List rgb, {
  required int channels,
  required int height,
  required int width,
  required bool nchw,
}) {
  assert(channels == 3, '输入图像固定为 RGB 三通道');
  final n = height * width;
  assert(rgb.length >= n * 3, '像素数据不足: ${rgb.length} < ${n * 3}');
  final out = Float32List(channels * n);
  for (var p = 0; p < n; p++) {
    for (var ch = 0; ch < channels; ch++) {
      final v = rgb[p * 3 + ch] / 127.5 - 1.0;
      out[nchw ? ch * n + p : p * channels + ch] = v;
    }
  }
  return out;
}

/// 模型输出张量数据 → RGB888，反归一化区间 [-1, 1]。
Uint8List styleOutputToRgb(
  List<double> values, {
  required int channels,
  required int height,
  required int width,
  required bool nchw,
}) {
  assert(channels == 3, '输出图像固定为 RGB 三通道');
  final n = height * width;
  assert(values.length >= n * channels);
  final rgb = Uint8List(n * 3);
  for (var p = 0; p < n; p++) {
    for (var ch = 0; ch < channels; ch++) {
      final v = nchw ? values[ch * n + p] : values[p * channels + ch];
      rgb[p * 3 + ch] = ((v + 1.0) * 127.5).round().clamp(0, 255);
    }
  }
  return rgb;
}

/// 按 offset/length 精确切出字节：rootBundle / toByteData 的底层 buffer
/// 可能带额外容量或偏移，整段取出会混入脏数据导致 invoke 挂起。
Uint8List bufferBytes(ByteData data) =>
    Uint8List.view(data.buffer, data.offsetInBytes, data.lengthInBytes);

/// flatbuffer 偏移 4 处的 'TFL3' 魔数，用于加载前的快速完整性检查。
bool hasTfliteMagic(Uint8List bytes) =>
    bytes.length >= 8 &&
    bytes[4] == 0x54 &&
    bytes[5] == 0x46 &&
    bytes[6] == 0x4c &&
    bytes[7] == 0x33;
