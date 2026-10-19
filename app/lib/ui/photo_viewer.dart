import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../core/history.dart';
import 'editor_screen.dart';

/// 全屏图片查看器：双指缩放/拖动/双击缩放，支持分享、继续编辑、删除。
/// 返回 true 表示该记录已被删除。
class PhotoViewerScreen extends StatefulWidget {
  final String path;
  final String? tag; // 使用的风格（可空）

  const PhotoViewerScreen({super.key, required this.path, this.tag});

  static Route<bool> route(String path, [String? tag]) =>
      MaterialPageRoute<bool>(
        builder: (_) => PhotoViewerScreen(path: path, tag: tag),
      );

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late final TransformationController _transform;
  bool _barsVisible = true;

  @override
  void initState() {
    super.initState();
    _transform = TransformationController();
  }

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  Future<void> _share() async {
    try {
      await Share.shareXFiles([XFile(widget.path)], text: '灵动图片');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('分享失败：$e')));
      }
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这张图？'),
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
      await HistoryStore.remove(widget.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('删除失败：$e')));
      }
      return;
    }
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<void> _edit() async {
    await Navigator.of(context).push(EditorScreen.route(widget.path));
    if (mounted) setState(() {}); // 返回后重载（编辑会另存新文件，本图不变）
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.path.split('/').last;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: GestureDetector(
          onTap: () => setState(() => _barsVisible = !_barsVisible),
          child: Text(
            widget.tag != null ? '${widget.tag} · $name' : name,
            style: const TextStyle(fontSize: 14),
          ),
        ),
        actions: [
          if (_barsVisible) ...[
            IconButton(
              tooltip: '继续编辑',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _edit,
            ),
            IconButton(
              tooltip: '分享',
              icon: const Icon(Icons.share_outlined),
              onPressed: _share,
            ),
            IconButton(
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
          ],
        ],
      ),
      body: GestureDetector(
        onTap: () => setState(() => _barsVisible = !_barsVisible),
        onDoubleTapDown: (d) {
          final scale = _transform.value.getMaxScaleOnAxis();
          if (scale > 1.4) {
            // 已放大 → 复位
            _transform.value = Matrix4.identity();
          } else {
            // 以点击位置为中心放大 2.5 倍
            const target = 2.5;
            final x = d.localPosition.dx * (1 - target);
            final y = d.localPosition.dy * (1 - target);
            _transform.value = Matrix4.identity()
              ..translateByDouble(x, y, 0, 1)
              ..scaleByDouble(target, target, 1, 1);
          }
        },
        child: InteractiveViewer(
          transformationController: _transform,
          maxScale: 5,
          child: Center(child: Image.file(File(widget.path))),
        ),
      ),
    );
  }
}
