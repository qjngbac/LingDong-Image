import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';

import '../core/anime_engine.dart';
import '../core/history.dart';
import '../core/working_image.dart';
import '../filters/film_presets.dart';
import 'widgets/film_views.dart';

class EditorScreen extends StatefulWidget {
  final String imagePath;

  const EditorScreen({super.key, required this.imagePath});

  static Route<bool> route(String imagePath) => MaterialPageRoute<bool>(
        builder: (_) => EditorScreen(imagePath: imagePath),
      );

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  WorkingImage? _original;
  ui.Image? _originalImg;
  ui.FragmentProgram? _program;

  WorkingImage? _stylizedRaw; // 模型原始输出（未混合）
  WorkingImage? _animeResult; // 按强度混合后的结果
  ui.Image? _animeResultImg;

  bool _running = false;
  String? _error;
  double _animeStrength = 0.8;
  int _presetIndex = 0;
  double _filmStrength = 1.0;
  bool _compare = false;
  double _split = 0.5;
  int _tab = 0; // 0 动漫 1 胶片

  @override
  void initState() {
    super.initState();
    _loadImage();
    FilmShaderHost.program
        .then((p) => mounted ? setState(() => _program = p) : null)
        .catchError((Object e) {
      debugPrint('shader 加载失败：$e');
    });
  }

  Future<void> _loadImage() async {
    try {
      final wi = await WorkingImage.fromFile(widget.imagePath);
      final uiImg = await wi.toUiImage();
      if (!mounted) return;
      setState(() {
        _original = wi;
        _originalImg = uiImg;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '加载图片失败：$e');
    }
  }

  WorkingImage get _base => _animeResult ?? _original!;
  ui.Image get _baseImg => _animeResultImg ?? _originalImg!;
  FilmPreset get _preset => kFilmPresets[_presetIndex];

  Future<void> _runAnime() async {
    if (_original == null || _running) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final raw = await AnimeEngine.instance.stylize(_original!);
      if (!mounted) return;
      setState(() {
        _stylizedRaw = raw;
      });
      await _applyAnimeStrength();
    } catch (e) {
      if (mounted) setState(() => _error = '动漫化失败：$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  /// 重新按强度混合（不重新推理）。
  Future<void> _applyAnimeStrength() async {
    final raw = _stylizedRaw;
    if (raw == null) return;
    final blended = WorkingImage.blend(_original!, raw, _animeStrength);
    final img = await blended.toUiImage();
    if (!mounted) return;
    setState(() {
      _animeResult = blended;
      _animeResultImg = img;
    });
  }

  Future<void> _clearAnime() async {
    setState(() {
      _stylizedRaw = null;
      _animeResult = null;
      _animeResultImg = null;
    });
  }

  /// 导出当前效果：动漫底图 + 胶片 shader 全分辨率渲染。
  Future<Uint8List> _exportBytes() async {
    final base = _base;
    if (_preset.isNone || _filmStrength <= 0 || _program == null) {
      return base.encodeJpeg();
    }
    final rendered = await _renderFilmToUiImage(base);
    final data =
        await rendered.toByteData(format: ui.ImageByteFormat.rawRgba);
    rendered.dispose();
    final rgba = data!.buffer.asUint8List();
    final wi = WorkingImage(
      rgb: _rgbaToRgb(rgba, base.width, base.height),
      width: base.width,
      height: base.height,
    );
    return wi.encodeJpeg();
  }

  Uint8List _rgbaToRgb(Uint8List rgba, int w, int h) {
    final out = Uint8List(w * h * 3);
    for (var i = 0, j = 0; i < out.length; i += 3, j += 4) {
      out[i] = rgba[j];
      out[i + 1] = rgba[j + 1];
      out[i + 2] = rgba[j + 2];
    }
    return out;
  }

  Future<ui.Image> _renderFilmToUiImage(WorkingImage base) async {
    final uiImg = await base.toUiImage();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final size = ui.Size(base.width.toDouble(), base.height.toDouble());
    canvas.drawRect(
      ui.Offset.zero & size,
      Paint()
        ..shader = buildFilmShader(
          _program!,
          image: uiImg,
          dstSize: size,
          dstOffset: ui.Offset.zero,
          preset: _preset,
          strength: _filmStrength,
        ),
    );
    final picture = recorder.endRecording();
    final rendered = await picture.toImage(base.width, base.height);
    uiImg.dispose();
    picture.dispose();
    return rendered;
  }

  Future<void> _save() async {
    if (_original == null || _running) return;
    try {
      final bytes = await _exportBytes();
      await Gal.putImageBytes(bytes, album: 'StyleTransfer');
      final path = await HistoryStore.dir();
      final file =
          File('${path.path}/styled_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await file.writeAsBytes(bytes);
      await HistoryStore.add(file.path);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存到相册（StyleTransfer 相册）')));
    } on GalException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：${e.type.message}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('编辑'),
        actions: [
          if (_originalImg != null)
            IconButton(
              tooltip: '前后对比',
              icon: Icon(_compare ? Icons.compare : Icons.compare_arrows),
              onPressed: () => setState(() => _compare = !_compare),
            ),
          IconButton(
            tooltip: '保存到相册',
            icon: const Icon(Icons.save_outlined),
            onPressed: _original == null || _running ? null : _save,
          ),
        ],
      ),
      body: _originalImg == null
          ? Center(
              child: Text(_error ?? '加载中…'))
          : Column(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_compare)
                        CompareView(
                          program: _program,
                          before: _originalImg!,
                          after: _baseImg,
                          preset: _preset,
                          strength: _filmStrength,
                          split: _split,
                          onSplitChanged: (v) => setState(() => _split = v),
                        )
                      else
                        FilmView(
                          program: _program,
                          image: _baseImg,
                          preset: _preset,
                          strength: _filmStrength,
                        ),
                      if (_running)
                        const ColoredBox(
                          color: Colors.black38,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 12),
                                Text('动漫化处理中…',
                                    style: TextStyle(color: Colors.white)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _controlPanel(),
              ],
            ),
    );
  }

  Widget _controlPanel() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('动漫化'), icon: Icon(Icons.auto_awesome)),
                ButtonSegment(value: 1, label: Text('胶片'), icon: Icon(Icons.filter_b_and_w)),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
            const SizedBox(height: 8),
            if (_tab == 0) _animeControls() else _filmControls(),
          ],
        ),
      ),
    );
  }

  Widget _animeControls() {
    final hasResult = _stylizedRaw != null;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: Icon(hasResult ? Icons.refresh : Icons.auto_awesome),
                label: Text(hasResult ? '重新生成' : '生成动漫风'),
                onPressed: _running ? null : _runAnime,
              ),
            ),
            if (hasResult)
              IconButton(
                tooltip: '移除动漫效果',
                icon: const Icon(Icons.undo),
                onPressed: _running ? null : _clearAnime,
              ),
          ],
        ),
        if (hasResult)
          Row(
            children: [
              const Text('强度'),
              Expanded(
                child: Slider(
                  value: _animeStrength,
                  divisions: 20,
                  label: '${(_animeStrength * 100).round()}%',
                  onChanged: (v) {
                    _animeStrength = v;
                    _applyAnimeStrength();
                  },
                ),
              ),
            ],
          ),
        if (AnimeEngine.instance.error != null)
          Text('模型加载失败：${AnimeEngine.instance.error}',
              style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
      ],
    );
  }

  Widget _filmControls() {
    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: kFilmPresets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final selected = i == _presetIndex;
              return ChoiceChip(
                label: Text(kFilmPresets[i].name),
                selected: selected,
                onSelected: (_) => setState(() => _presetIndex = i),
              );
            },
          ),
        ),
        Row(
          children: [
            const Text('强度'),
            Expanded(
              child: Slider(
                value: _filmStrength,
                divisions: 20,
                label: '${(_filmStrength * 100).round()}%',
                onChanged: _preset.isNone
                    ? null
                    : (v) => setState(() => _filmStrength = v),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
