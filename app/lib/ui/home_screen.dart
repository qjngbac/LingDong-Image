import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemNavigator;
import 'package:image_picker/image_picker.dart';

import '../core/anime_engine.dart';
import '../core/history.dart';
import 'batch_screen.dart';
import 'editor_screen.dart';
import 'photo_viewer.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // 日期分组在加载时算好：build 里做文件 stat 会让每次重建都卡一下。
  Map<String, List<HistoryEntry>> _groups = const {};
  bool _loadingHistory = true;

  int get _totalCount =>
      _groups.values.fold(0, (sum, items) => sum + items.length);

  @override
  void initState() {
    super.initState();
    // 后台静默预热模型，首页不再展示引擎状态
    AnimeEngine.instance.preload().catchError((Object e) {
      debugPrint('模型预热失败：$e');
    });
    _reloadHistory();
  }

  Future<void> _reloadHistory() async {
    final entries = await HistoryStore.load();
    final groups = <String, List<HistoryEntry>>{};
    for (final e in entries) {
      groups.putIfAbsent(_dateLabel(await _mtimeOf(e.path)), () => []).add(e);
    }
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _loadingHistory = false;
    });
  }

  Future<DateTime> _mtimeOf(String path) async {
    try {
      return await File(path).lastModified();
    } catch (_) {
      return DateTime.now();
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // 首页按返回直接退出太容易误触，要求两下之内才算确认。
  DateTime? _lastBackAt;

  Widget _withExitGuard(Widget child) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        final now = DateTime.now();
        final last = _lastBackAt;
        _lastBackAt = now;
        if (last != null && now.difference(last) < const Duration(seconds: 2)) {
          SystemNavigator.pop();
          return;
        }
        _showMessage('再按一次返回键退出');
      },
      child: child,
    );
  }

  Future<void> _openEditor(String path) async {
    await Navigator.of(context).push(EditorScreen.route(path));
    _reloadHistory(); // 无论是否保存都刷新
  }

  Future<void> _openViewer(HistoryEntry entry) async {
    final deleted = await Navigator.of(
      context,
    ).push<bool>(PhotoViewerScreen.route(entry.path, entry.tag));
    if (deleted == true) _reloadHistory();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(source: source, imageQuality: 95);
      if (xfile == null || !mounted) return;
      await _openEditor(xfile.path);
    } catch (e) {
      _showMessage('选图失败：$e');
    }
  }

  Future<void> _pickBatch() async {
    try {
      final files = await ImagePicker().pickMultiImage(imageQuality: 95);
      if (files.isEmpty || !mounted) return;
      await Navigator.of(
        context,
      ).push(BatchScreen.route(files.map((f) => f.path).toList()));
      _reloadHistory();
    } catch (e) {
      _showMessage('选图失败：$e');
    }
  }

  Future<void> _deleteHistory(HistoryEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: const Text('仅删除应用内记录，已保存到相册的原图不受影响'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await HistoryStore.remove(entry.path);
    } catch (e) {
      _showMessage('删除失败：$e');
    }
    _reloadHistory();
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空全部作品记录？'),
        content: Text('将删除应用内保存的 $_totalCount 张副本（不影响系统相册）'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await HistoryStore.clearAll();
    } catch (e) {
      _showMessage('清空失败：$e');
    }
    _reloadHistory();
  }

  String _dateLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    final diff = today.difference(day).inDays;
    if (diff <= 0) return '今天';
    if (diff == 1) return '昨天';
    return '${d.year}年${d.month}月${d.day}日';
  }

  @override
  Widget build(BuildContext context) => _withExitGuard(_homeScaffold());

  Widget _homeScaffold() {
    return Scaffold(
      appBar: AppBar(title: const Text('灵动图片')),
      body: RefreshIndicator(
        onRefresh: _reloadHistory,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('从相册选图'),
                    onPressed: () => _pick(ImageSource.gallery),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('拍照'),
                    onPressed: () => _pick(ImageSource.camera),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.burst_mode_outlined),
                label: const Text('批量处理（一次多张，统一风格）'),
                onPressed: _pickBatch,
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Text('我的作品', style: Theme.of(context).textTheme.titleMedium),
                if (_totalCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      '$_totalCount 张（点开查看，长按删除）',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                const Spacer(),
                if (_totalCount > 0)
                  TextButton(
                    onPressed: _clearAll,
                    child: Text(
                      '清空',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 13,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            if (_totalCount == 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Text(
                    _loadingHistory ? '加载中…' : '还没有作品，选张照片试试吧\n（保存后自动出现在这里）',
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else ...[
              for (final entry in _groups.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 6),
                  child: Text(
                    entry.key,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: entry.value.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 3,
                    crossAxisSpacing: 3,
                  ),
                  itemBuilder: (context, i) {
                    final e = entry.value[i];
                    return GestureDetector(
                      onTap: () => _openViewer(e),
                      onLongPress: () => _deleteHistory(e),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.file(
                              File(e.path),
                              fit: BoxFit.cover,
                              cacheWidth: 300,
                              errorBuilder: (_, _, _) =>
                                  const ColoredBox(color: Colors.black12),
                            ),
                            if (e.tag != null)
                              Align(
                                alignment: Alignment.bottomLeft,
                                child: Container(
                                  margin: const EdgeInsets.all(4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    e.tag!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
