import 'dart:isolate';
import 'dart:typed_data';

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

  test('输入张量元素总数与 styleTensorShape 一致', () {
    const side = 2;
    final rgb = Uint8List.fromList([
      0, 0, 0, 255, 255, 255, //
      128, 128, 128, 0, 0, 255,
    ]);
    for (final nchw in [true, false]) {
      final shape = styleTensorShape(
        nchw: nchw,
        channels: 3,
        height: side,
        width: side,
      );
      final data = styleInputFromRgb(
        rgb,
        channels: 3,
        height: side,
        width: side,
        nchw: nchw,
      );
      expect(data.length, shape.reduce((a, b) => a * b));
    }
  });

  test('输入归一化到 [-1, 1]', () {
    final data = styleInputFromRgb(
      Uint8List.fromList([0, 128, 255]),
      channels: 3,
      height: 1,
      width: 1,
      nchw: false,
    );
    expect(data[0], closeTo(-1.0, 1e-6));
    expect(data[1], closeTo(0.0039, 1e-3));
    expect(data[2], closeTo(1.0, 1e-6));
  });

  test('输出反归一化并夹到 0..255，与输入互为逆运算', () {
    const nchw = false;
    final rgb = Uint8List.fromList([0, 42, 255, 7, 8, 9]);
    final input = styleInputFromRgb(
      rgb,
      channels: 3,
      height: 2,
      width: 1,
      nchw: nchw,
    );
    final out = styleOutputToRgb(
      input,
      channels: 3,
      height: 2,
      width: 1,
      nchw: nchw,
    );
    expect(out, rgb);

    final clipped = styleOutputToRgb(
      [-3, 0, 3, 0.5, 0.5, 0.5],
      channels: 3,
      height: 2,
      width: 1,
      nchw: nchw,
    );
    expect(clipped[0], 0);
    expect(clipped[2], 255);
  });

  test('NCHW 与 NHWC 写出的是同一份数据的两种摆放', () {
    final rgb = Uint8List.fromList(List.generate(2 * 2 * 3, (i) => i * 10));
    final nchw = styleInputFromRgb(
      rgb,
      channels: 3,
      height: 2,
      width: 2,
      nchw: true,
    );
    final nhwc = styleInputFromRgb(
      rgb,
      channels: 3,
      height: 2,
      width: 2,
      nchw: false,
    );
    for (var ch = 0; ch < 3; ch++) {
      for (var p = 0; p < 4; p++) {
        expect(nchw[ch * 4 + p], nhwc[p * 3 + ch]);
      }
    }
  });

  test('TFL3 魔数与字节偏移切片', () {
    final header = Uint8List.fromList([1, 2, 3, 4, 0x54, 0x46, 0x4c, 0x33]);
    expect(hasTfliteMagic(header), isTrue);
    expect(hasTfliteMagic(Uint8List(8)), isFalse);
    expect(hasTfliteMagic(Uint8List(7)), isFalse);

    final padded = Uint8List(24);
    padded.setRange(8, 16, header);
    final view = bufferBytes(ByteData.sublistView(padded, 8, 16));
    expect(view.length, 8);
    expect(hasTfliteMagic(view), isTrue);
  });
}
