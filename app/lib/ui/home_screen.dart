import 'dart:io';

import 'package:flutter/material.dart';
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
  List<String> _history = const [];

  @override
  void initState() {
    super.initState();
    // 后台静默预热模型，首页不再展示引擎状态
    AnimeEngine.instance.preload().catchError((Object _) {});
    _reloadHistory();
  }

  Future<void> _reloadHistory() async {
    final list = await HistoryStore.load();
    if (mounted) setState(() => _history = list);
  }

  Future<void> _openEditor(String path) async {
    await Navigator.of(context).push(EditorScreen.route(path));
    _reloadHistory(); // 无论是否保存都刷新
  }

  Future<void> _openViewer(String path) async {
    final deleted =
        await Navigator.of(context).push<bool>(PhotoViewerScreen.route(path));
    if (deleted == true) {
      _reloadHistory();
    }
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(source: source, imageQuality: 95);
      if (xfile == null || !mounted) return;
      await _openEditor(xfile.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('选图失败：$e')));
      }
    }
  }

  Future<void> _pickBatch() async {
    try {
      final files = await ImagePicker().pickMultiImage(imageQuality: 95);
      if (files.isEmpty || !mounted) return;
      await Navigator.of(context)
          .push(BatchScreen.route(files.map((f) => f.path).toList()));
      _reloadHistory();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('选图失败：$e')));
      }
    }
  }

  Future<void> _deleteHistory(int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条记录？'),
        content: const Text('仅删除应用内记录，已保存到相册的原图不受影响'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final file = File(_history[index]);
    if (file.existsSync()) file.deleteSync();
    await HistoryStore.rebuildFromDir();
    _reloadHistory();
  }

  @override
  Widget build(BuildContext context) {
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
                if (_history.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text('${_history.length} 张（点开查看，长按删除）',
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (_history.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: Text('还没有作品，选张照片试试吧\n（保存后自动出现在这里）',
                    textAlign: TextAlign.center)),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _history.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 3,
                  crossAxisSpacing: 3,
                ),
                itemBuilder: (context, i) {
                  return GestureDetector(
                    onTap: () => _openViewer(_history[i]),
                    onLongPress: () => _deleteHistory(i),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image.file(File(_history[i]),
                          fit: BoxFit.cover,
                          cacheWidth: 300,
                          errorBuilder: (_, _, _) =>
                              const ColoredBox(color: Colors.black12)),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
