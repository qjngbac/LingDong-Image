import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/anime_engine.dart';
import '../core/history.dart';
import 'editor_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _engineReady = false;
  String? _engineError;
  List<String> _history = const [];

  @override
  void initState() {
    super.initState();
    AnimeEngine.instance.ensureLoaded().then((_) {
      if (mounted) setState(() => _engineReady = true);
    }).catchError((Object e) {
      if (mounted) setState(() => _engineError = AnimeEngine.instance.error);
    });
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('StyleTransfer 图片风格转换')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _engineCard(),
          const SizedBox(height: 12),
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
                        fit: BoxFit.cover, errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black12)),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _engineCard() {
    final theme = Theme.of(context);
    if (_engineError != null) {
      return Card(
        color: theme.colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text('动漫化模型加载失败：$_engineError',
              style: TextStyle(color: theme.colorScheme.onErrorContainer)),
        ),
      );
    }
    return Card(
      child: ListTile(
        leading: Icon(
          _engineReady ? Icons.auto_awesome : Icons.hourglass_top,
          color: _engineReady ? theme.colorScheme.primary : Colors.grey,
        ),
        title: const Text('动漫化引擎'),
        subtitle: Text(_engineReady ? '模型就绪（AnimeGANv2，离线可用）' : '正在加载模型…'),
      ),
    );
  }
}
