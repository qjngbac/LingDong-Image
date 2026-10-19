import 'package:flutter/material.dart';

import '../../core/anime_engine.dart';
import '../../filters/film_presets.dart';

/// 横向单选芯片条：动漫风格、胶片预设、批量页共用。
class PresetChipStrip extends StatelessWidget {
  final List<String> labels;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool enabled;
  final double height;
  final EdgeInsets padding;

  const PresetChipStrip({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onSelected,
    this.enabled = true,
    this.height = 40,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: padding,
        itemCount: labels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) => ChoiceChip(
          label: Text(labels[i]),
          selected: i == selectedIndex,
          onSelected: enabled ? (_) => onSelected(i) : null,
        ),
      ),
    );
  }
}

/// 编辑页底部面板：动漫化标签页内容。
class AnimePanel extends StatelessWidget {
  final int styleIndex;
  final ValueChanged<int> onStyleChanged;
  final bool hasResult;
  final bool running;
  final VoidCallback onRun;
  final VoidCallback onClear;
  final double animeStrength;
  final ValueChanged<double> onStrengthChanged;
  final VoidCallback? onStrengthChangeStart;
  final String? timeInfo;

  const AnimePanel({
    super.key,
    required this.styleIndex,
    required this.onStyleChanged,
    required this.hasResult,
    required this.running,
    required this.onRun,
    required this.onClear,
    required this.animeStrength,
    required this.onStrengthChanged,
    this.onStrengthChangeStart,
    required this.timeInfo,
  });

  @override
  Widget build(BuildContext context) {
    final style = kAnimeStyles[styleIndex];
    return Column(
      children: [
        PresetChipStrip(
          labels: [for (final s in kAnimeStyles) s.label],
          selectedIndex: styleIndex,
          enabled: !running,
          onSelected: (i) {
            if (i != styleIndex) onStyleChanged(i);
          },
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: Icon(hasResult ? Icons.refresh : Icons.auto_awesome),
                label: Text(
                  running
                      ? '生成中…'
                      : hasResult
                      ? '重新生成'
                      : '生成${style.label}风',
                ),
                onPressed: running ? null : onRun,
              ),
            ),
            if (hasResult)
              IconButton(
                tooltip: '移除动漫效果',
                icon: const Icon(Icons.undo),
                onPressed: running ? null : onClear,
              ),
          ],
        ),
        if (hasResult)
          Row(
            children: [
              const Text('强度'),
              Expanded(
                child: Slider(
                  value: animeStrength,
                  label: '${(animeStrength * 100).round()}%',
                  onChanged: onStrengthChanged,
                  onChangeStart: onStrengthChangeStart == null
                      ? null
                      : (_) => onStrengthChangeStart!(),
                ),
              ),
              if (timeInfo != null && timeInfo!.isNotEmpty)
                Flexible(
                  child: Text(
                    timeInfo!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// 编辑页底部面板：胶片/艺术效果标签页内容。
class FilmPanel extends StatelessWidget {
  final int presetIndex;
  final ValueChanged<int> onPresetChanged;
  final double filmStrength;
  final ValueChanged<double> onStrengthChanged;
  final VoidCallback? onStrengthChangeStart;

  const FilmPanel({
    super.key,
    required this.presetIndex,
    required this.onPresetChanged,
    required this.filmStrength,
    required this.onStrengthChanged,
    this.onStrengthChangeStart,
  });

  @override
  Widget build(BuildContext context) {
    final preset = kFilmPresets[presetIndex];
    return Column(
      children: [
        PresetChipStrip(
          labels: [for (final p in kFilmPresets) p.name],
          selectedIndex: presetIndex,
          onSelected: onPresetChanged,
        ),
        Row(
          children: [
            const Text('强度'),
            Expanded(
              child: Slider(
                value: filmStrength,
                label: '${(filmStrength * 100).round()}%',
                onChanged: preset.isNone ? null : onStrengthChanged,
                onChangeStart: preset.isNone || onStrengthChangeStart == null
                    ? null
                    : (_) => onStrengthChangeStart!(),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
