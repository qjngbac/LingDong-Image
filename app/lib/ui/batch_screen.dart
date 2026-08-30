import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';

import '../core/anime_engine.dart';
import '../core/history.dart';
import '../core/render.dart';
import '../core/working_image.dart';
import '../filters/film_presets.dart';

enum _ItemStatus { waiting, running, done, failed }

class _BatchItem {
  final String path;
  _ItemStatus status = _ItemStatus.waiting;
  _BatchItem(this.path);
}

/// 批量处理：多选图片 → 统一风格 → 队列处理 → 自动保存相册。
class BatchScreen extends StatefulWidget {
  final List<String> imagePaths;

  const BatchScreen({super.key, required this.imagePaths});

  static Route<bool> route(List<String> paths) => MaterialPageRoute<bool>(
        builder: (_) => BatchScreen(imagePaths: paths),
      );

  @override
  State<BatchScreen> createState() => _BatchScreenState();
}

class _BatchScreenState extends State<BatchScreen> {
  late final List<_BatchItem> _items;
  ui.FragmentProgram? _program;
  bool _running = false;
  int _done = 0;
  int _failed = 0;

  int _styleIndex = 0;
  bool _animeEnabled = true;
  double _animeStrength = 0.8;
  int _presetIndex = 0;
  double _filmStrength = 1.0;

  String get _currentTag {
    if (_animeEnabled) {
      final style = kAnimeStyles[_styleIndex].label;
      final preset = kFilmPresets[_presetIndex];
      return preset.isNone ? style : '$style+滤镜';
    }
    final preset = kFilmPresets[_presetIndex];
    return preset.isNone ? '原片' : preset.name;
  }

  @override
  void initState() {
    super.initState();
    _items = [for (final p in widget.imagePaths) _BatchItem(p)];
    FilmShaderHost.program
        .then((p) => mounted ? setState(() => _program = p) : null)
        .catchError((Object _) {});
  }

  Future<void> _run() async {
    if (_running || _program == null) return;
    setState(() {
      _running = true;
      _done = 0;
      _failed = 0;
      for (final item in _items) {
        item.status = _ItemStatus.waiting;
      }
    });
    for (var i = 0; i < _items.length; i++) {      final item = _items[i];
      if (!mounted) return;
      setState(() => item.status = _ItemStatus.running);
      try {
        final bytes = await _processOne(item.path);
        await Gal.putImageBytes(bytes, album: '灵动图片');
        await HistoryStore.add(bytes, tag: _currentTag);
        if (!mounted) return;
        setState(() {
          item.status = _ItemStatus.done;
          _done++;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          item.status = _ItemStatus.failed;
          _failed++;
        });
      }
    }
    if (!mounted) return;
    setState(() => _running = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('批量完成：成功 $_done 张${_failed > 0 ? '，失败 $_failed 张' : ''}')));
  }

  Future<Uint8List> _processOne(String path) async {
    final original = await WorkingImage.fromFile(path);
    final originalImg = await original.toUiImage();
    ui.Image? animeImg;
    try {
      if (_animeEnabled) {
        final small = await AnimeEngine.instance
            .stylize(original, styleKey: kAnimeStyles[_styleIndex].key);
        animeImg = await small.toUiImage();
      }
      final preset = kFilmPresets[_presetIndex];
      return await FinalRenderer.render(
        program: _program!,
        original: originalImg,
        anime: animeImg,
        width: original.width,
        height: original.height,
        preset: preset,
        animeStrength: animeImg != null ? _animeStrength : 0.0,
        filmStrength: preset.isNone ? 0.0 : _filmStrength,
      );    } finally {
      originalImg.dispose();
      animeImg?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('批量处理（${_items.length} 张）')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('动漫化'),
                  selected: _animeEnabled,
                  onSelected: _running
                      ? null
                      : (v) => setState(() => _animeEnabled = v),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Slider(
                    value: _animeStrength,
                    label: '动漫 ${(_animeStrength * 100).round()}%',
                    divisions: 20,
                    onChanged: _animeEnabled && !_running
                        ? (v) => setState(() => _animeStrength = v)
                        : null,
                  ),
                ),
              ],
            ),
          ),
          if (_animeEnabled)
            SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: kAnimeStyles.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, i) => ChoiceChip(
                  label: Text(kAnimeStyles[i].label),
                  selected: i == _styleIndex,
                  onSelected:
                      _running ? null : (_) => setState(() => _styleIndex = i),
                ),
              ),
            ),
          SizedBox(
            height: 48,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: kFilmPresets.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => ChoiceChip(
                label: Text(kFilmPresets[i].name),
                selected: i == _presetIndex,
                onSelected:
                    _running ? null : (_) => setState(() => _presetIndex = i),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: Row(
              children: [
                const Text('滤镜强度'),
                Expanded(
                  child: Slider(
                    value: _filmStrength,
                    label: '${(_filmStrength * 100).round()}%',
                    divisions: 20,
                    onChanged: kFilmPresets[_presetIndex].isNone || _running
                        ? null
                        : (v) => setState(() => _filmStrength = v),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.play_arrow),
                label: Text(_running
                    ? '处理中 $_done/${_items.length}'
                    : '开始处理并保存'),
                onPressed: _running ? null : _run,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _items.length,
              itemBuilder: (context, i) {
                final item = _items[i];
                return ListTile(
                  dense: true,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(File(item.path),
                        width: 48, height: 48, fit: BoxFit.cover, cacheWidth: 96),
                  ),
                  title: Text(item.path.split('/').last,
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: _statusIcon(item.status),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusIcon(_ItemStatus status) {
    switch (status) {
      case _ItemStatus.waiting:
        return const Icon(Icons.schedule, color: Colors.grey);
      case _ItemStatus.running:
        return const SizedBox(
            width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2));
      case _ItemStatus.done:
        return const Icon(Icons.check_circle, color: Colors.green);
      case _ItemStatus.failed:
        return const Icon(Icons.error, color: Colors.red);
    }
  }
}
