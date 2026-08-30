import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// 一条作品记录。
class HistoryEntry {
  final String path;
  final String? tag; // 使用的风格/滤镜名（旧记录为 null）

  const HistoryEntry(this.path, [this.tag]);

  Map<String, dynamic> toJson() => {'p': path, if (tag != null) 't': tag};
}

/// 作品记录：导出到相册的同时，应用内保存一份中等分辨率副本（长边 1080）
/// 用于首页网格与查看器，空间占用约为全图的十分之一。
class HistoryStore {
  static const _maxEntries = 60;
  static const _previewSide = 1080;

  static Future<Directory> dir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/history');
    await d.create(recursive: true);
    return d;
  }

  static File _indexFile(Directory dir) => File('${dir.path}/index.json');

  static Future<List<HistoryEntry>> load() async {
    final file = _indexFile(await dir());
    if (!file.existsSync()) return <HistoryEntry>[];
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      final entries = <HistoryEntry>[];
      if (decoded is List) {
        for (final e in decoded) {
          // v1: 字符串路径列表；v2: {p, t}
          if (e is String) {
            entries.add(HistoryEntry(e));
          } else if (e is Map) {
            entries.add(HistoryEntry(e['p'] as String, e['t'] as String?));
          }
        }
      }
      final valid = entries.where((e) => File(e.path).existsSync()).toList();
      // 必须落成可变列表（const/视图列表不可 remove，保存时会崩）
      return List<HistoryEntry>.of(valid);
    } catch (_) {
      return <HistoryEntry>[];
    }
  }

  /// 保存中等分辨率副本并插入记录（新记录插最前，超出上限删最旧）。
  static Future<String> add(Uint8List fullBytes, {String? tag}) async {
    final d = await dir();
    final preview = _downscale(fullBytes);
    final ext = 'jpg';
    final file = File(
        '${d.path}/styled_${DateTime.now().millisecondsSinceEpoch}.$ext');
    await file.writeAsBytes(preview);

    final entries = await load();
    entries
      ..removeWhere((e) => e.path == file.path)
      ..insert(0, HistoryEntry(file.path, tag));
    while (entries.length > _maxEntries) {
      final removed = entries.removeLast();
      final f = File(removed.path);
      if (f.existsSync()) f.deleteSync();
    }
    _indexFile(d).writeAsStringSync(jsonEncode(entries));
    return file.path;
  }

  /// 以目录实际存在的文件为准重建索引（删除文件后调用）。
  static Future<void> rebuildFromDir() async {
    final d = await dir();
    final files = d
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jpg') || f.path.endsWith('.png'))
        .where((f) => !f.path.endsWith('index.json'))
        .map((f) => f.path)
        .toList()
      ..sort((a, b) => b.compareTo(a));
    final entries = files
        .take(_maxEntries)
        .map((p) => HistoryEntry(p))
        .toList();
    _indexFile(d).writeAsStringSync(jsonEncode(entries));
  }

  /// 清空全部应用内作品记录（不影响相册）。
  static Future<void> clearAll() async {
    final d = await dir();
    for (final e in d.listSync()) {
      try {
        await e.delete();
      } catch (_) {}
    }
  }

  static Uint8List _downscale(Uint8List fullBytes) {
    final image = img.decodeJpg(fullBytes);
    if (image == null) return fullBytes;
    final longSide =
        image.width > image.height ? image.width : image.height;
    if (longSide <= _previewSide) return fullBytes;
    final scale = _previewSide / longSide;
    final resized = img.copyResize(
      image,
      width: (image.width * scale).round(),
      height: (image.height * scale).round(),
      interpolation: img.Interpolation.average,
    );
    return Uint8List.fromList(img.encodeJpg(resized, quality: 85));
  }
}
