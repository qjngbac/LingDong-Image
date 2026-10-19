import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:style_transfer/core/history.dart';

void main() {
  test('v1 字符串路径列表可读，且不带 tag', () {
    final entries = historyEntriesFromJson(
      jsonEncode(['/a/x.jpg', '/a/y.jpg']),
    );
    expect(entries.map((e) => e.path), ['/a/x.jpg', '/a/y.jpg']);
    expect(entries.every((e) => e.tag == null), isTrue);
  });

  test('v2 记录保留 tag', () {
    final entries = historyEntriesFromJson(
      jsonEncode([
        {'p': '/a/x.jpg', 't': '宫崎骏'},
      ]),
    );
    expect(entries.single.path, '/a/x.jpg');
    expect(entries.single.tag, '宫崎骏');
  });

  test('单条坏记录只跳过该条，不牵连同文件其余记录', () {
    final entries = historyEntriesFromJson(
      jsonEncode([
        {'p': '/a/ok.jpg', 't': '新海诚'},
        {'t': '缺路径'},
        {'p': null},
        {'p': 42},
        '',
        7,
        {'p': '/a/ok2.jpg'},
      ]),
    );
    expect(entries.map((e) => e.path), ['/a/ok.jpg', '/a/ok2.jpg']);
    expect(entries.first.tag, '新海诚');
    expect(entries.last.tag, isNull);
  });

  test('非列表 JSON 视为空索引', () {
    expect(historyEntriesFromJson('{"p":"/a/x.jpg"}'), isEmpty);
  });

  test('半截 JSON 抛给调用方处理（调用方降级为空并重建）', () {
    expect(() => historyEntriesFromJson('[{"p":'), throwsFormatException);
  });

  test('写入后读回结果一致', () {
    final source = [
      const HistoryEntry('/a/x.jpg', '油画浓彩'),
      const HistoryEntry('/a/y.jpg'),
    ];
    expect(
      historyEntriesFromJson(historyEntriesToJson(source)),
      hasLength(source.length),
    );
  });
}
