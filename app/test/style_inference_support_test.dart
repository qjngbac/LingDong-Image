import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:style_transfer/core/style_inference_support.dart';

void main() {
  test('风格推理响应通过握手端口返回主 isolate', () async {
    final responses = ReceivePort();
    addTearDown(responses.close);
    final responder = StyleInferenceResponder();

    expect(responder.acceptHandshake({'respPort': responses.sendPort}), isTrue);
    responder.send({
      'id': 7,
      'small': <int>[1, 2, 3],
    });

    expect(await responses.first.timeout(const Duration(seconds: 1)), {
      'id': 7,
      'small': <int>[1, 2, 3],
    });
  });

  test('NHWC 风格模型保持 [批次, 高, 宽, 通道] 形状', () {
    expect(
      styleTensorShape(nchw: false, channels: 3, height: 256, width: 256),
      [1, 256, 256, 3],
    );
  });

  test('NCHW 人像模型保持 [批次, 通道, 高, 宽] 形状', () {
    expect(styleTensorShape(nchw: true, channels: 3, height: 512, width: 512), [
      1,
      3,
      512,
      512,
    ]);
  });
}
