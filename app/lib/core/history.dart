import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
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

/// 解析索引：v1 是字符串路径列表，v2 是 {p, t}。坏记录只跳过该条，
/// 不能因为一条异常就整个列表读不出来。
List<HistoryEntry> historyEntriesFromJson(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! List) return <HistoryEntry>[];
  final entries = <HistoryEntry>[];
  for (final e in decoded) {
    if (e is String) {
      if (e.isNotEmpty) entries.add(HistoryEntry(e));
    } else if (e is Map) {
      final path = e['p'];
      if (path is! String || path.isEmpty) continue;
      final tag = e['t'];
      entries.add(HistoryEntry(path, tag is String ? tag : null));
    }
  }
  return entries;
}

String historyEntriesToJson(List<HistoryEntry> entries) =>
    jsonEncode(entries.map((e) => e.toJson()).toList());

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

  static Future<List<HistoryEntry>> _readIndex(Directory d) async {
    final file = _indexFile(d);
    if (!await file.exists()) return <HistoryEntry>[];
    try {
      return historyEntriesFromJson(await file.readAsString());
    } catch (_) {
      return <HistoryEntry>[];
    }
  }

  static Future<List<HistoryEntry>> load() async {
    final d = await dir();
    final entries = await _readIndex(d);
    final valid = <HistoryEntry>[];
    for (final e in entries) {
      if (await File(e.path).exists()) valid.add(e);
    }
    if (valid.length != entries.length) await _saveIndex(d, valid);
    return valid;
  }

  /// 保存中等分辨率副本并插入记录（新记录插最前，超出上限删最旧）。
  static Future<String> add(Uint8List fullBytes, {String? tag}) async {
    final d = await dir();
    final preview = await downscaleJpeg(fullBytes, longSide: _previewSide);
    final file = File(
      '${d.path}/styled_${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(preview, flush: true);

    final entries = await load();
    entries
      ..removeWhere((e) => e.path == file.path)
      ..insert(0, HistoryEntry(file.path, tag));
    final dropped = entries.length > _maxEntries
        ? List<HistoryEntry>.of(entries.sublist(_maxEntries))
        : const <HistoryEntry>[];
    if (dropped.isNotEmpty) entries.removeRange(_maxEntries, entries.length);
    // 先落索引再删文件：中途失败只会留下不可见的孤儿文件，
    // 反过来做会让索引指向已不存在的记录。
    await _saveIndex(d, entries);
    for (final e in dropped) {
      final f = File(e.path);
      if (await f.exists()) await f.delete();
    }
    return file.path;
  }

  /// 删除单条记录，保留其它记录的 tag（按目录重建会丢风格标签）。
  static Future<void> remove(String path) async {
    final d = await dir();
    final entries = await _readIndex(d)
      ..removeWhere((e) => e.path == path);
    await _saveIndex(d, entries);
    final f = File(path);
    if (await f.exists()) await f.delete();
  }

  /// 以目录实际存在的文件为准重建索引（索引损坏时的恢复手段）。
  static Future<void> rebuildFromDir() async {
    final d = await dir();
    final tags = {for (final e in await _readIndex(d)) e.path: e.tag};
    final paths = <String>[];
    await for (final entity in d.list()) {
      if (entity is! File) continue;
      if (!entity.path.endsWith('.jpg') && !entity.path.endsWith('.png')) {
        continue;
      }
      paths.add(entity.path);
    }
    paths.sort((a, b) => b.compareTo(a));
    await _saveIndex(d, [
      for (final p in paths.take(_maxEntries)) HistoryEntry(p, tags[p]),
    ]);
  }

  /// 清空全部应用内作品记录（不影响相册）。
  static Future<void> clearAll() async {
    final d = await dir();
    final entities = await d.list().toList();
    for (final entity in entities) {
      try {
        await entity.delete();
      } catch (_) {}
    }
  }

  /// 先写临时文件再改名，避免写入中途掉电把索引变成半截 JSON。
  static Future<void> _saveIndex(
    Directory d,
    List<HistoryEntry> entries,
  ) async {
    final file = _indexFile(d);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(historyEntriesToJson(entries), flush: true);
    await tmp.rename(file.path);
  }
}

/// 长边超过 [longSide] 时缩小并重编码；解码 + 缩放 + 编码都在后台 isolate。
Future<Uint8List> downscaleJpeg(
  Uint8List fullBytes, {
  int longSide = 1080,
  int quality = 85,
}) => Isolate.run(() {
  final image = img.decodeJpg(fullBytes);
  if (image == null) return fullBytes;
  if (math.max(image.width, image.height) <= longSide) return fullBytes;
  final scale = longSide / math.max(image.width, image.height);
  final resized = img.copyResize(
    image,
    width: (image.width * scale).round(),
    height: (image.height * scale).round(),
    interpolation: img.Interpolation.average,
  );
  return img.encodeJpg(resized, quality: quality);
});
