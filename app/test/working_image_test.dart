import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:style_transfer/core/working_image.dart';

void main() {
  test('blend：t=0 返回 a，t=1 返回 b，t=0.5 取中值', () {
    final a = WorkingImage(
      rgb: Uint8List.fromList([0, 0, 0, 100, 100, 100]),
      width: 2,
      height: 1,
    );
    final b = WorkingImage(
      rgb: Uint8List.fromList([200, 200, 200, 200, 200, 200]),
      width: 2,
      height: 1,
    );

    expect(WorkingImage.blend(a, b, 0).rgb, a.rgb);
    expect(WorkingImage.blend(a, b, 1).rgb, b.rgb);
    expect(
      WorkingImage.blend(a, b, 0.5).rgb,
      orderedEquals([100, 100, 100, 150, 150, 150]),
    );
  });

  test('resize：等比放大后像素数正确', () {
    final src = Uint8List(2 * 2 * 3);
    for (var i = 0; i < src.length; i++) {
      src[i] = (i * 7) % 256;
    }
    final out = WorkingImage.resizeRgbBilinear(src, 2, 2, 4, 4);
    expect(out.length, 4 * 4 * 3);
  });
}
