import 'package:flutter/material.dart';

import '../../core/anime_engine.dart';
import '../../filters/film_presets.dart';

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
  final String? error;
  final int quality;
  final ValueChanged<int> onQualityChanged;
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
    required this.error,
    required this.quality,
    required this.onQualityChanged,
    required this.timeInfo,
  });

  @override
  Widget build(BuildContext context) {
    final style = kAnimeStyles[styleIndex];
    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: kAnimeStyles.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              return ChoiceChip(
                label: Text(kAnimeStyles[i].label),
                selected: i == styleIndex,
                onSelected: running
                    ? null
                    : (_) {
                        if (i != styleIndex) onStyleChanged(i);
                      },
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                icon: Icon(hasResult ? Icons.refresh : Icons.auto_awesome),
                label: Text(running
                    ? '生成中…'
                    : hasResult
                        ? '重新生成'
                        : '生成${style.label}风'),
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
                ),
              ),
            ],
          ),
        if (style.supportsQuality)
          Row(
            children: [
              const Text('画质'),
              const SizedBox(width: 8),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: kQualityFast, label: Text('快速')),
                  ButtonSegment(value: kQualityHd, label: Text('高清')),
                ],
                selected: {quality},
                onSelectionChanged: running
                    ? null
                    : (s) {
                        if (s.first != quality) onQualityChanged(s.first);
                      },
              ),
              if (timeInfo != null)
                Expanded(
                  child: Text(timeInfo!,
                      textAlign: TextAlign.end,
                      style: Theme.of(context).textTheme.bodySmall),
                ),
            ],
          ),
        if (error != null)
          Text(error!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: Theme.of(context).colorScheme.error, fontSize: 12)),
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

  const FilmPanel({
    super.key,
    required this.presetIndex,
    required this.onPresetChanged,
    required this.filmStrength,
    required this.onStrengthChanged,
  });

  @override
  Widget build(BuildContext context) {
    final preset = kFilmPresets[presetIndex];
    return Column(
      children: [
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: kFilmPresets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              return ChoiceChip(
                label: Text(kFilmPresets[i].name),
                selected: i == presetIndex,
                onSelected: (_) => onPresetChanged(i),
              );
            },
          ),
        ),
        Row(
          children: [
            const Text('强度'),
            Expanded(
              child: Slider(
                value: filmStrength,
                label: '${(filmStrength * 100).round()}%',
                onChanged: preset.isNone ? null : onStrengthChanged,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
