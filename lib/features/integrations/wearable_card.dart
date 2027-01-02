import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/action_motion.dart';
import '../../core/widgets/pulse_ui.dart';
import 'band_art.dart';
import 'wearable_sources.dart';

class WearableCard extends StatefulWidget {
  const WearableCard({
    super.key,
    required this.source,
    required this.onConnect,
    required this.onSync,
    required this.onDisconnect,
  });
  final WearableSource source;
  final VoidCallback? onConnect, onSync, onDisconnect;
  @override
  State<WearableCard> createState() => _WearableCardState();
}

class _WearableCardState extends State<WearableCard> {
  WearableMetric? _selected;
  @override
  Widget build(BuildContext context) {
    final source = widget.source;
    final result = source.connected ? source.result : null;
    final coverage = result?.coverage;
    final muted = PulseColors.mutedOf(context);
    final busy = !source.loaded || source.syncing;
    final active = source.metrics.contains(_selected) ? _selected : null;
    final subtitle = !source.loaded
        ? '读取连接状态…'
        : !source.connected
        ? source.description
        : source.syncing
        ? '正在同步'
        : source.failed
        ? '上次同步未完成'
        : result?.partial == true
        ? '还有历史记录待同步'
        : source.lastSyncMs > 0
        ? '最近同步 ${DateFormat('M/d HH:mm').format(DateTime.fromMillisecondsSinceEpoch(source.lastSyncMs))}'
        : '等待首次同步';
    final label = source.syncing
        ? '正在同步'
        : !source.connected
        ? source.connectLabel
        : source.failed
        ? '重新同步'
        : result?.partial == true
        ? '继续同步'
        : '立即同步';
    final accent = source.accent;
    final tint = Color.alphaBlend(
      accent.withValues(alpha: PulseColors.isDark(context) ? .16 : .19),
      PulseColors.surfaceOf(context),
    );
    return BentoCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [tint, PulseColors.surfaceOf(context)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            source.connected ? Icons.cloud_done_rounded : Icons.cloud_outlined,
                            size: 16,
                            color: source.connected ? PulseColors.workout : muted,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              source.connected
                                  ? (source.autoSync ? '已连接 · 自动同步' : '已连接')
                                  : source.loaded
                                  ? '未连接'
                                  : '读取中',
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                      Text(
                        source.title,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
                      ),
                      const SizedBox(height: 3),
                      Text(subtitle, style: TextStyle(color: muted, fontSize: 12)),
                    ],
                  ),
                ),
                BandArt(color: accent, size: 96),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (result != null) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final (key, value) in [
                        ('新增', result.totalInserted),
                        ('更新', result.updated),
                        ('跳过', result.totalSkipped),
                      ])
                        Text(
                          '$key $value',
                          style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                  if (result.needsReview > 0)
                    Text(
                      '${result.needsReview} 条重叠记录已保留，请核对',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.error),
                    ),
                  const SizedBox(height: 8),
                ],
                LayoutBuilder(
                  builder: (context, space) {
                    if (source.metrics.isEmpty) return const SizedBox.shrink();
                    final maxColumns = (space.maxWidth / MediaQuery.textScalerOf(context).scale(52))
                        .floor()
                        .clamp(1, 5);
                    final rows = (source.metrics.length / maxColumns).ceil();
                    final columns = (source.metrics.length / rows).ceil();
                    return Wrap(
                      alignment: WrapAlignment.center,
                      runSpacing: 4,
                      children: [
                        for (final metric in source.metrics)
                          SizedBox(
                            width: space.maxWidth / columns,
                            child: _MetricButton(
                              metric: metric,
                              count: metric.count(coverage),
                              showCount: coverage?.isNotEmpty == true,
                              selected: active == metric,
                              onTap:
                                  coverage == null || !metric.details.keys.any(coverage.containsKey)
                                  ? null
                                  : () => setState(
                                      () => _selected = active == metric ? null : metric,
                                    ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                AnimatedSize(
                  duration: PulseMotion.durationOf(context, PulseMotion.fast),
                  curve: PulseMotion.smooth,
                  child: active == null || coverage == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final entry in active.details.entries)
                                if (coverage.containsKey(entry.key))
                                  Text(
                                    '${entry.value} ${coverage[entry.key]}',
                                    style: TextStyle(fontSize: 12, color: muted),
                                  ),
                            ],
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: HSLColor.fromColor(accent)
                              .withLightness(.39)
                              .withSaturation(.89)
                              .toColor(),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 46),
                        ),
                        onPressed: busy
                            ? null
                            : source.connected
                            ? widget.onSync
                            : widget.onConnect,
                        icon: source.syncing
                            ? ActivityIcon(Activity.syncing, color: muted)
                            : Icon(
                                source.connected ? Icons.sync_rounded : Icons.link_rounded,
                                size: 19,
                              ),
                        label: Text(label),
                      ),
                    ),
                    if (source.connected) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: '断开连接',
                        onPressed: busy ? null : widget.onDisconnect,
                        icon: Icon(Icons.link_off_rounded, color: muted),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricButton extends StatelessWidget {
  const _MetricButton({
    required this.metric,
    required this.count,
    required this.showCount,
    required this.selected,
    required this.onTap,
  });
  final WearableMetric metric;
  final int? count;
  final bool showCount;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final color = metric.color;
    return Semantics(
      button: onTap != null,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: PulseMotion.durationOf(context, PulseMotion.fast),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: selected ? .12 : 0),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Icon(metric.icon, color: color, size: 21),
              const SizedBox(height: 4),
              if (showCount && count == null) const Text('—', style: TextStyle(fontSize: 17)),
              if (count != null)
                FittedBox(
                  child: AnimatedCountText(
                    value: count!.toDouble(),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
              Text(
                metric.label,
                style: TextStyle(fontSize: 12, color: PulseColors.mutedOf(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
