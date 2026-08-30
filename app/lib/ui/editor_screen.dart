import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

import '../core/anime_engine.dart';
import '../core/history.dart';
import '../core/render.dart';
import '../core/working_image.dart';
import '../filters/film_presets.dart';
import 'widgets/edit_panels.dart';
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

  ui.Image? _animeSmallImg; // 模型原生分辨率结果（GPU 上混合/放大）

  bool _running = false;
  bool _peekOriginal = false; // 长按临时看原图
  bool _saving = false;
  String? _error;
  double _animeStrength = 0.8;
  int _styleIndex = 0;
  int _quality = kQualityFast; // 快速 256 / 高清 512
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

  @override
  void dispose() {
    _originalImg?.dispose();
    _animeSmallImg?.dispose();
    super.dispose();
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

  bool get _hasAnime => _animeSmallImg != null;
  FilmPreset get _preset => kFilmPresets[_presetIndex];
  bool get _filmActive => !_preset.isNone && _filmStrength > 0;

  String? get _timeInfo {
    final ms = AnimeEngine.instance.lastDurationMs;
    if (!_hasAnime || ms == null) return null;
    final backend = AnimeEngine.instance.lastBackend ?? 'CPU';
    return '${(ms / 1000).toStringAsFixed(1)} 秒 · $backend';
  }

  Future<void> _runAnime() async {
    if (_original == null || _running) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final small = await AnimeEngine.instance.stylize(
        _original!,
        styleKey: kAnimeStyles[_styleIndex].key,
        quality: _quality,
      );
      final img = await small.toUiImage();
      if (!mounted) return;
      setState(() {
        _animeSmallImg?.dispose();
        _animeSmallImg = img;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _clearAnime() async {
    setState(() {
      _animeSmallImg?.dispose();
      _animeSmallImg = null;
    });
  }

  Future<Uint8List> _exportBytes({bool png = false}) async {
    final program = _program;
    final original = _originalImg;
    if (program == null || original == null) {
      throw Exception('尚未就绪');
    }
    return FinalRenderer.render(
      program: program,
      original: original,
      anime: _animeSmallImg,
      width: _original!.width,
      height: _original!.height,
      preset: _preset,
      animeStrength: _hasAnime ? _animeStrength : 0.0,
      filmStrength: _filmActive ? _filmStrength : 0.0,
      png: png,
    );
  }

  Future<void> _save() async {
    if (_original == null || _running || _saving) return;
    final format = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.image),
              title: const Text('保存为 JPEG（推荐，体积小）'),
              onTap: () => Navigator.pop(context, 'jpeg'),
            ),
            ListTile(
              leading: const Icon(Icons.hide_image),
              title: const Text('保存为 PNG（无损，体积大）'),
              onTap: () => Navigator.pop(context, 'png'),
            ),
          ],
        ),
      ),
    );
    if (format == null || !mounted) return;
    setState(() => _saving = true);
    try {
      final bytes = await _exportBytes(png: format == 'png');
      await Gal.putImageBytes(bytes, album: '灵动图片');
      final dir = await HistoryStore.dir();
      final ext = format == 'png' ? 'png' : 'jpg';
      final file =
          File('${dir.path}/styled_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await file.writeAsBytes(bytes);
      await HistoryStore.add(file.path);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存到相册（灵动图片相册）')));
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
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    if (_original == null || _running || _saving) return;
    setState(() => _saving = true);
    try {
      final bytes = await _exportBytes();
      final dir = await HistoryStore.dir();
      final file =
          File('${dir.path}/share_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([XFile(file.path)], text: '灵动图片');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('分享失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('灵动图片'),
        actions: [
          if (_originalImg != null)
            IconButton(
              tooltip: '前后对比',
              icon: Icon(_compare ? Icons.compare : Icons.compare_arrows),
              onPressed: () => setState(() => _compare = !_compare),
            ),
          if (_originalImg != null)
            IconButton(
              tooltip: '分享',
              icon: const Icon(Icons.share_outlined),
              onPressed: _saving ? null : _share,
            ),
          IconButton(
            tooltip: '保存到相册',
            icon: const Icon(Icons.save_outlined),
            onPressed: _original == null || _running || _saving ? null : _save,
          ),
        ],
      ),
      body: _originalImg == null
          ? Center(child: Text(_error ?? '加载中…'))
          : Column(
              children: [
                Expanded(
                  child: Listener(
                    onPointerDown: (_) {
                      if (!_compare) setState(() => _peekOriginal = true);
                    },
                    onPointerUp: (_) => setState(() => _peekOriginal = false),
                    onPointerCancel: (_) => setState(() => _peekOriginal = false),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_peekOriginal)
                          RawImage(
                            image: _originalImg,
                            fit: BoxFit.contain,
                          )
                        else if (_compare)
                          CompareView(
                            program: _program,
                            before: _originalImg!,
                            after: _originalImg!,
                            anime: _animeSmallImg,
                            preset: _preset,
                            strength: _filmStrength,
                            animeStrength: _hasAnime ? _animeStrength : 0.0,
                            split: _split,
                            onSplitChanged: (v) => setState(() => _split = v),
                          )
                        else
                          FilmView(
                            program: _program,
                            image: _originalImg!,
                            anime: _animeSmallImg,
                            preset: _preset,
                            strength: _filmStrength,
                            animeStrength: _hasAnime ? _animeStrength : 0.0,
                          ),
                        if (_running || _saving)
                          const ColoredBox(
                            color: Colors.black38,
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(),
                                  SizedBox(height: 12),
                                  Text('处理中…',
                                      style: TextStyle(color: Colors.white)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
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
                ButtonSegment(value: 1, label: Text('效果'), icon: Icon(Icons.filter_b_and_w)),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
            const SizedBox(height: 8),
            if (_tab == 0)
              AnimePanel(
                styleIndex: _styleIndex,
                onStyleChanged: (i) {
                  setState(() {
                    _styleIndex = i;
                    _error = null;
                  });
                  if (_hasAnime) _runAnime(); // 切风格自动重跑
                },
                hasResult: _hasAnime,
                running: _running,
                onRun: _runAnime,
                onClear: _clearAnime,
                animeStrength: _animeStrength,
                onStrengthChanged: (v) => setState(() => _animeStrength = v),
                error: _error,
                quality: _quality,
                onQualityChanged: (q) {
                  setState(() {
                    _quality = q;
                    _error = null;
                  });
                  if (_hasAnime) _runAnime(); // 切画质自动重跑
                },
                timeInfo: _timeInfo,
              )
            else
              FilmPanel(
                presetIndex: _presetIndex,
                onPresetChanged: (i) => setState(() => _presetIndex = i),
                filmStrength: _filmStrength,
                onStrengthChanged: (v) => setState(() => _filmStrength = v),
              ),
          ],
        ),
      ),
    );
  }
}
