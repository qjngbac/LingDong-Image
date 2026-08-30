import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 历史记录：导出的成图存应用文档目录，index.json 只记文件路径。
class HistoryStore {
  static const _maxEntries = 60;

  static Future<Directory> dir() async {
    final docs = await getApplicationDocumentsDirectory();
    final d = Directory('${docs.path}/history');
    await d.create(recursive: true);
    return d;
  }

  static File _indexFile(Directory dir) => File('${dir.path}/index.json');

  static Future<List<String>> load() async {
    final file = _indexFile(await dir());
    if (!file.existsSync()) return <String>[];
    try {
      final list = jsonDecode(file.readAsStringSync()) as List<dynamic>;
      // 必须落成可变列表（const/视图列表不可 remove，保存时会崩）
      return List<String>.of(
          list.cast<String>().where((p) => File(p).existsSync()));
    } catch (_) {
      return <String>[];
    }
  }

  static Future<void> add(String path) async {
    final file = _indexFile(await dir());
    final entries = await load();
    entries
      ..remove(path)
      ..insert(0, path);
    while (entries.length > _maxEntries) {
      final removed = entries.removeLast();
      final f = File(removed);
      if (f.existsSync()) f.deleteSync();
    }
    file.writeAsStringSync(jsonEncode(entries));
  }

  /// 以目录实际存在的文件为准重建索引（删除文件后调用）。
  static Future<void> rebuildFromDir() async {
    final d = await dir();
    final files = d
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.jpg') || f.path.endsWith('.png'))
        .map((f) => f.path)
        .toList()
      ..sort((a, b) => b.compareTo(a));
    _indexFile(d).writeAsStringSync(jsonEncode(files.take(_maxEntries)));
  }
}
