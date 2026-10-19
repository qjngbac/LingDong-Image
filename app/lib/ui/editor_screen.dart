import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/anime_engine.dart';
import '../core/history.dart';
import '../core/render.dart';
import '../core/working_image.dart';
import '../filters/film_presets.dart';
import 'widgets/edit_panels.dart';
import 'widgets/film_views.dart';

/// 编辑器状态快照（撤销/重作用；ui.Image 的释放由 _release 统一按引用判定）。
class _EditorSnapshot {
  final ui.Image? animeImg;
  final double animeStrength;
  final double filmStrength;
  final int presetIndex;

  _EditorSnapshot(
    this.animeImg,
    this.animeStrength,
    this.filmStrength,
    this.presetIndex,
  );
}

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

  late String _sourcePath = widget.imagePath;

  ui.Image? _animeSmallImg; // 模型原生分辨率结果（GPU 上混合/放大）

  bool _running = false;
  bool _peekOriginal = false; // 长按临时看原图
  bool _saving = false;
  String? _error;
  double _animeStrength = 0.8;
  int _styleIndex = 0;
  int _presetIndex = 0;
  double _filmStrength = 1.0;
  bool _compare = false;
  double _split = 0.5;
  int _tab = 0; // 0 动漫 1 效果

  int _elapsedSec = 0;
  Timer? _ticker;

  final List<_EditorSnapshot> _undoStack = [];
  final List<_EditorSnapshot> _redoStack = [];
  static const _undoCap = 12;

  @override
  void initState() {
    super.initState();
    _loadImage();
    FilmShaderHost.program
        .then((p) {
          if (mounted) setState(() => _program = p);
        })
        .catchError((Object e) {
          debugPrint('shader 加载失败：$e');
        });
  }

  /// 当前图片仍被快照引用时不能释放；撤销栈里的图片可能在栈外再被引用一次。
  bool _animeReferenced(ui.Image image) =>
      identical(image, _animeSmallImg) ||
      _undoStack.any((s) => identical(s.animeImg, image)) ||
      _redoStack.any((s) => identical(s.animeImg, image));

  void _releaseAnime(ui.Image? image) {
    if (image == null || _animeReferenced(image)) return;
    image.dispose();
  }

  /// 统一释放当前与撤销/重做栈引用的所有动漫结果图（去重防二次 dispose）。
  /// 退出页面或重载图片（裁剪）时调用。
  void _releaseAllAnimeImages() {
    final images = <ui.Image>{
      ?_animeSmallImg,
      for (final s in _undoStack) ?s.animeImg,
      for (final s in _redoStack) ?s.animeImg,
    };
    _animeSmallImg = null;
    _undoStack.clear();
    _redoStack.clear();
    for (final image in images) {
      image.dispose();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _originalImg?.dispose();
    _releaseAllAnimeImages();
    super.dispose();
  }

  Future<void> _loadImage() => _loadFromPath(widget.imagePath);

  Future<void> _loadFromPath(String path) async {
    try {
      final wi = await WorkingImage.fromFile(path);
      final uiImg = await wi.toUiImage();
      if (!mounted) {
        uiImg.dispose();
        return;
      }
      final old = _originalImg;
      setState(() {
        _releaseAllAnimeImages();
        _original = wi;
        _originalImg = uiImg;
        _sourcePath = path;
        _error = null;
      });
      old?.dispose();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '加载图片失败：$e');
    }
  }

  bool get _hasAnime => _animeSmallImg != null;
  FilmPreset get _preset => kFilmPresets[_presetIndex];
  bool get _filmActive => !_preset.isNone && _filmStrength > 0;

  String get _timeInfo {
    final ms = AnimeEngine.instance.lastDurationMs;
    if (!_hasAnime || ms == null) return '';
    final backend = AnimeEngine.instance.lastBackend ?? 'CPU';
    return '${(ms / 1000).toStringAsFixed(1)} 秒 · $backend';
  }

  // ---- 撤销/重做 ----
  _EditorSnapshot _snapshot() => _EditorSnapshot(
    _animeSmallImg,
    _animeStrength,
    _filmStrength,
    _presetIndex,
  );

  void _pushUndo() {
    _undoStack.add(_snapshot());
    while (_undoStack.length > _undoCap) {
      _releaseAnime(_undoStack.removeAt(0).animeImg);
    }
    final discarded = List<_EditorSnapshot>.of(_redoStack);
    _redoStack.clear();
    for (final s in discarded) {
      _releaseAnime(s.animeImg);
    }
  }

  void _applySnapshot(_EditorSnapshot s) {
    setState(() {
      _animeSmallImg = s.animeImg;
      _animeStrength = s.animeStrength;
      _filmStrength = s.filmStrength;
      _presetIndex = s.presetIndex;
    });
  }

  void _undo() {
    if (_undoStack.isEmpty || _running) return;
    _redoStack.add(_snapshot());
    _applySnapshot(_undoStack.removeLast());
  }

  void _redo() {
    if (_redoStack.isEmpty || _running) return;
    _undoStack.add(_snapshot());
    _applySnapshot(_redoStack.removeLast());
  }

  // ---- 裁剪 ----
  Future<void> _crop() async {
    try {
      final cropped = await ImageCropper().cropImage(
        sourcePath: _sourcePath,
        uiSettings: [
          AndroidUiSettings(
            toolbarTitle: '裁剪与旋转',
            lockAspectRatio: false,
            initAspectRatio: CropAspectRatioPreset.original,
            aspectRatioPresets: const [
              CropAspectRatioPreset.original,
              CropAspectRatioPreset.square,
              CropAspectRatioPreset.ratio4x3,
              CropAspectRatioPreset.ratio3x2,
              CropAspectRatioPreset.ratio16x9,
            ],
          ),
        ],
      );
      if (cropped == null) return;
      await _loadFromPath(cropped.path);
    } catch (e) {
      if (mounted) setState(() => _error = '裁剪失败：$e');
    }
  }

  // ---- 动漫化 ----
  void _startTicker() {
    _elapsedSec = 0;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _running) setState(() => _elapsedSec++);
    });
  }

  Future<void> _runAnime() async {
    final original = _original;
    if (original == null || _running) return;
    setState(() {
      _running = true;
      _error = null;
    });
    _startTicker();
    try {
      final small = await AnimeEngine.instance.stylize(
        original,
        styleKey: kAnimeStyles[_styleIndex].key,
      );
      final img = await small.toUiImage();
      if (!mounted) {
        img.dispose();
        return;
      }
      _pushUndo();
      final old = _animeSmallImg;
      setState(() => _animeSmallImg = img);
      _releaseAnime(old);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      _ticker?.cancel();
      if (mounted) setState(() => _running = false);
    }
  }

  void _clearAnime() {
    if (!_hasAnime) return;
    _pushUndo();
    final old = _animeSmallImg;
    setState(() => _animeSmallImg = null);
    _releaseAnime(old);
  }

  // ---- 导出 ----
  Future<Uint8List> _exportBytes({bool png = false}) async {
    final program = _program;
    final originalImg = _originalImg;
    final original = _original;
    if (program == null || originalImg == null || original == null) {
      throw Exception('尚未就绪');
    }
    return FinalRenderer.render(
      program: program,
      original: originalImg,
      anime: _animeSmallImg,
      width: original.width,
      height: original.height,
      preset: _preset,
      animeStrength: _hasAnime ? _animeStrength : 0.0,
      filmStrength: _filmActive ? _filmStrength : 0.0,
      png: png,
    );
  }

  String get _currentTag {
    if (_hasAnime) {
      final style = kAnimeStyles[_styleIndex].label;
      return _filmActive ? '$style+滤镜' : style;
    }
    if (_filmActive) return _preset.name;
    return '原片';
  }

  Future<void> _showMessage(String message) async {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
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
      await HistoryStore.add(bytes, tag: _currentTag);
      await _showMessage('已保存到相册（灵动图片相册）');
    } on GalException catch (e) {
      await _showMessage('保存失败：${e.type.message}');
    } catch (e) {
      await _showMessage('保存失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    if (_original == null || _running || _saving) return;
    setState(() => _saving = true);
    try {
      final bytes = await _exportBytes();
      // 分享用的临时文件不能落在 history 目录：那里按目录重建索引时会被当成作品。
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/share_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([XFile(file.path)], text: '灵动图片');
    } catch (e) {
      await _showMessage('分享失败：$e');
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
          IconButton(
            tooltip: '撤销',
            icon: const Icon(Icons.undo),
            onPressed: _undoStack.isEmpty || _running ? null : _undo,
          ),
          IconButton(
            tooltip: '重做',
            icon: const Icon(Icons.redo),
            onPressed: _redoStack.isEmpty || _running ? null : _redo,
          ),
          IconButton(
            tooltip: '裁剪/旋转',
            icon: const Icon(Icons.crop_rotate),
            onPressed: _running || _saving ? null : _crop,
          ),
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
              onPressed: _saving || _running ? null : _share,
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
                      if (!_compare && mounted) {
                        setState(() => _peekOriginal = true);
                      }
                    },
                    onPointerUp: (_) {
                      if (mounted) setState(() => _peekOriginal = false);
                    },
                    onPointerCancel: (_) {
                      if (mounted) setState(() => _peekOriginal = false);
                    },
                    child: RepaintBoundary(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (_peekOriginal)
                            RawImage(image: _originalImg, fit: BoxFit.contain)
                          else if (_compare)
                            CompareView(
                              program: _program,
                              image: _originalImg!,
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
                            ColoredBox(
                              color: Colors.black38,
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const CircularProgressIndicator(),
                                    const SizedBox(height: 12),
                                    Text(
                                      _running
                                          ? '处理中… ${_elapsedSec > 0 ? '$_elapsedSec 秒' : ''}'
                                          : '保存中…',
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                _controlPanel(),
              ],
            ),
    );
  }

  Widget _errorBanner() {
    final error = _error;
    if (error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        error,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Theme.of(context).colorScheme.error,
          fontSize: 12,
        ),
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
                ButtonSegment(
                  value: 0,
                  label: Text('动漫化'),
                  icon: Icon(Icons.auto_awesome),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text('效果'),
                  icon: Icon(Icons.filter_b_and_w),
                ),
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
                onStrengthChangeStart: _hasAnime ? _pushUndo : null,
                timeInfo: _timeInfo,
              )
            else
              FilmPanel(
                presetIndex: _presetIndex,
                onPresetChanged: (i) {
                  if (i == _presetIndex) return;
                  _pushUndo();
                  setState(() => _presetIndex = i);
                },
                filmStrength: _filmStrength,
                onStrengthChanged: (v) => setState(() => _filmStrength = v),
                onStrengthChangeStart: _filmActive ? _pushUndo : null,
              ),
            _errorBanner(),
          ],
        ),
      ),
    );
  }
}
