import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/anime_engine.dart';
import '../core/history.dart';
import 'batch_screen.dart';
import 'editor_screen.dart';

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
    HistoryStore.load().then((list) {
      if (mounted) setState(() => _history = list);
    });
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(source: source, imageQuality: 95);
      if (xfile == null || !mounted) return;
      final saved = await Navigator.of(context).push<bool>(EditorScreen.route(xfile.path));
      if (saved == true) {
        final list = await HistoryStore.load();
        if (mounted) setState(() => _history = list);
      }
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
      final saved = await Navigator.of(context)
          .push<bool>(BatchScreen.route(files.map((f) => f.path).toList()));
      if (saved == true) {
        final list = await HistoryStore.load();
        if (mounted) setState(() => _history = list);
      }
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
        content: const Text('会同时删除保存的处理结果文件'),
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
    final list = await HistoryStore.load();
    if (mounted) setState(() => _history = list);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('灵动图片')),
      body: ListView(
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
              const SizedBox(width: 12),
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
          Text('最近处理', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_history.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: Text('还没有记录，选张照片试试吧')),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _history.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemBuilder: (context, i) {
                return InkWell(
                  onLongPress: () => _deleteHistory(i),
                  onTap: () async {
                    final saved = await Navigator.of(context)
                        .push<bool>(EditorScreen.route(_history[i]));
                    if (saved == true) {
                      final list = await HistoryStore.load();
                      if (mounted) setState(() => _history = list);
                    }
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(File(_history[i]),
                        fit: BoxFit.cover,
                        cacheWidth: 300,
                        errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black12)),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
