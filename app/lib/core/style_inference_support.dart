import 'dart:isolate';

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
