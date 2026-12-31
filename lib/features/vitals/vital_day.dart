import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import 'vital_models.dart';

typedef VitalDay = ({DateTime date, String source, String metric, String unit});

DateTime vitalLocalTime(VitalRecord r) => DateTime.fromMillisecondsSinceEpoch(
  r.recordedAt,
  isUtc: true,
).add(Duration(minutes: r.tzOffsetMinutes));

/// 手录、血压配对、带场景的记录保留各自的操作入口。
VitalDay? syncedVitalDay(VitalRecord r) {
  if (r.externalId == null ||
      r.measurementGroupId != null ||
      r.deletedAt != null ||
      !const {'spo2', 'resting_hr', 'daily_min_hr'}.contains(r.metricType)) {
    return null;
  }
  final time = vitalLocalTime(r);
  return (
    date: DateTime.utc(time.year, time.month, time.day),
    source: r.sourceId,
    metric: r.metricType,
    unit: r.unit,
  );
}

/// 仓储按记录地时间倒序返回，第一条即该组最新读数。
Map<VitalDay, List<VitalRecord>> groupSyncedVitals(List<VitalRecord> records) {
  final days = <VitalDay, List<VitalRecord>>{};
  for (final record in records) {
    final day = syncedVitalDay(record);
    if (day != null) (days[day] ??= []).add(record);
  }
  return days;
}

String _number(double value) => value.toString().replaceFirst(RegExp(r'\.0$'), '');
String _unit(String unit) => unit == '%' || unit.isEmpty ? unit : ' $unit';
String vitalReading(VitalRecord r) => '${_number(r.valueNum)}${_unit(r.unit)}';

String _range(List<VitalRecord> samples) {
  final values = samples.map((r) => r.valueNum);
  final min = values.reduce(math.min);
  final max = values.reduce(math.max);
  if (min == max) return '均为 ${vitalReading(samples.first)}';
  return '范围 ${_number(min)}–${_number(max)}${_unit(samples.first.unit)}';
}

void dismissVital(BuildContext context, WidgetRef ref, VitalRecord record) {
  final repo = ref.read(vitalsRepositoryProvider);
  final label = VitalMetricKind.tryFromCode(record.metricType)?.label ?? record.metricType;
  repo?.softDeleteVital(record.id);
  showUndoSnackBar(
    context,
    message: '已删除 $label ${vitalReading(record)}',
    onUndo: () => repo?.restoreVital(record.id),
  );
}

Color vitalAccent(String metric) => switch (metric) {
  'spo2' => PulseColors.water,
  'resting_hr' => PulseColors.sleep,
  _ => PulseColors.vitals,
};

/// 时间轴与列表一样按测量地的时钟排列，只使用这组读数。
class VitalSampleTrace extends StatelessWidget {
  const VitalSampleTrace(this.samples, {super.key, this.compact = false});

  final List<VitalRecord> samples;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final points = downsamplePoints([
      for (final r in samples.reversed)
        TrendPoint(
          timestampMs: vitalLocalTime(r).millisecondsSinceEpoch,
          tzOffsetMinutes: 0,
          value: r.valueNum,
        ),
    ], maxPoints: compact ? 14 : 96);
    return RepaintBoundary(
      child: MiniLineSparkline(
        values: [for (final p in points) p.value],
        timestamps: [for (final p in points) p.timestampMs],
        color: vitalAccent(samples.first.metricType),
        height: compact ? 22 : 78,
        smooth: true,
      ),
    );
  }
}

class VitalDayTile extends StatelessWidget {
  const VitalDayTile({super.key, required this.day, required this.samples, this.sourceName});

  final VitalDay day;
  final List<VitalRecord> samples;
  final String? sourceName;

  @override
  Widget build(BuildContext context) {
    final latest = samples.first;
    final metric = VitalMetricKind.tryFromCode(day.metric)!;
    final clock = DateFormat('HH:mm').format(vitalLocalTime(latest));
    final date = DateFormat('yyyy年M月d日').format(day.date);
    final multi = samples.length > 1;
    final label = [
      metric.label,
      date,
      ?sourceName,
      '最新 $clock',
      vitalReading(latest),
      if (multi) '${samples.length} 次',
      if (multi) _range(samples),
      '查看明细',
    ].join('，');
    final sub = TextStyle(
      color: PulseColors.mutedOf(context),
      fontSize: 12,
      height: 1.35,
      fontWeight: FontWeight.w500,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    void open() =>
        Navigator.of(context).push(PulsePageRoute<void>(builder: (_) => VitalDayScreen(day: day)));
    return Semantics(
      button: true,
      label: label,
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context);
              final wide = constraints.maxWidth >= scale.scale(95);
              final split = multi && constraints.maxWidth < scale.scale(85);
              final reading = Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: _number(latest.valueNum)),
                    TextSpan(
                      text: _unit(day.unit),
                      style: sub.copyWith(
                        fontSize: day.unit == '%' ? 15 : 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                style: TextStyle(
                  color: PulseColors.inkOf(context),
                  fontSize: 21,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (multi && wide)
                    Row(
                      children: [
                        Flexible(
                          child: FittedBox(fit: BoxFit.scaleDown, child: reading),
                        ),
                        const SizedBox(width: 9),
                        Expanded(child: VitalSampleTrace(samples, compact: true)),
                      ],
                    )
                  else
                    FittedBox(fit: BoxFit.scaleDown, child: reading),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      multi && !split ? '$clock · ${samples.length} 次' : clock,
                      style: sub,
                    ),
                  ),
                  if (split)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('${samples.length} 次', style: sub),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class VitalDayScreen extends ConsumerWidget {
  const VitalDayScreen({super.key, required this.day});
  final VitalDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final metric = VitalMetricKind.tryFromCode(day.metric)!;
    final window = vitalWindowProvider((day: day.date, limit: null));
    final data = ref.watch(window);
    final source = ref
        .watch(dataSourcesStreamProvider)
        .value
        ?.where((s) => s.id == day.source)
        .firstOrNull
        ?.displayName;
    return Scaffold(
      appBar: AppBar(title: Text('${metric.label}明细')),
      body: SafeArea(
        child: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(window),
              child: const Text('加载失败，点击重试'),
            ),
          ),
          data: (records) {
            final samples = records.where((r) => syncedVitalDay(r) == day).toList();
            if (samples.isEmpty) return const Center(child: Text('当天暂无记录'));
            final clock = DateFormat('HH:mm');
            final date = DateFormat('yyyy年M月d日').format(day.date);
            final muted = PulseColors.mutedOf(context);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [date, ?source].join(' · '),
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                      const SizedBox(height: 5),
                      if (samples.length > 1)
                        Text(
                          '共 ${samples.length} 次 · ${_range(samples)}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                      if (samples.length > 1 && MediaQuery.sizeOf(context).height > 520) ...[
                        const SizedBox(height: 16),
                        VitalSampleTrace(samples),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (final endpoint in [samples.last, samples.first])
                              Text(
                                clock.format(vitalLocalTime(endpoint)),
                                style: TextStyle(fontSize: 12, color: muted),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: Material(
                    color: PulseColors.surfaceOf(context),
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 110),
                      itemCount: samples.length,
                      separatorBuilder: (_, _) => Divider(
                        indent: 22,
                        endIndent: 22,
                        height: 1,
                        color: PulseColors.hairlineOf(context),
                      ),
                      itemBuilder: (context, i) {
                        final r = samples[i];
                        return Dismissible(
                          key: ValueKey('sample_${r.id}'),
                          direction: DismissDirection.endToStart,
                          onDismissed: (_) => dismissVital(context, ref, r),
                          background: const ColoredBox(
                            color: PulseColors.vitalsHeroStart,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: Padding(
                                padding: EdgeInsets.only(right: 22),
                                child: Icon(Icons.delete_outline_rounded, color: Colors.white),
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  clock.format(vitalLocalTime(r)),
                                  style: TextStyle(
                                    color: muted,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Flexible(
                                  child: Text(
                                    vitalReading(r),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
