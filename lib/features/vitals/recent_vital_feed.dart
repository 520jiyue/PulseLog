import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import 'blood_pressure.dart';
import 'vital_day.dart';
import 'vital_models.dart';

typedef _MetricColumn = ({String code, String label, IconData icon});

const _columns = <_MetricColumn>[
  (code: 'spo2', label: '最新血氧', icon: Icons.water_drop_rounded),
  (code: 'daily_min_hr', label: '最低心率', icon: Icons.favorite_rounded),
  (code: 'resting_hr', label: '静息心率', icon: Icons.monitor_heart_rounded),
];

class _Day {
  final synced = <VitalDay, List<VitalRecord>>{};
  final other = <Widget>[];
}

class RecentVitalFeed extends ConsumerWidget {
  const RecentVitalFeed({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentVitalsProvider);
    final rows = recent.value ?? const <VitalRecord>[];
    if (recent.hasError) return const Center(child: Text('最近记录暂时无法加载'));
    if (rows.isEmpty) {
      if (recent.isLoading) return const SizedBox(height: 56);
      return const PulseEmptyState(
        icon: Icons.monitor_heart_rounded,
        accentColor: PulseColors.vitals,
        title: '暂无体征记录',
      );
    }

    final days = _buildDays(context, ref, rows);
    final keys = days.values.expand((d) => d.synced.keys);
    final metrics = keys.map((k) => k.metric).toSet();
    final columns = _columns.where((c) => metrics.contains(c.code)).toList();
    final sources = keys.map((k) => k.source).toSet();
    final names = <String, String>{};
    if (sources.length > 1) {
      final known = ref.watch(dataSourcesStreamProvider).value;
      for (final id in sources) {
        names[id] =
            known?.where((s) => s.id == id).firstOrNull?.displayName ?? '设备 ${names.length + 1}';
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: '最近记录'),
        GroupedListCard(
          dividerIndent: 16,
          children: [
            if (columns.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: _row(
                  const _ColumnTitle('日期', inset: 16),
                  _cells(
                    columns,
                    (c) => _ColumnTitle(c.label, icon: c.icon, color: vitalAccent(c.code)),
                  ),
                ),
              ),
            for (final entry in days.entries)
              _dayRow(context, entry.key, entry.value, columns, names),
          ],
        ),
      ],
    );
  }

  // 日期列占固定比例，采样较密的血氧列给趋势图多留一点宽度。
  Widget _row(Widget date, Widget content) => Row(
    children: [
      Expanded(flex: 10, child: date),
      Expanded(flex: 36, child: content),
    ],
  );

  Widget _cells(List<_MetricColumn> columns, Widget Function(_MetricColumn) cell) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final c in columns)
        Expanded(flex: columns.length == 2 && c.code == 'spo2' ? 5 : 4, child: cell(c)),
    ],
  );

  Widget _dayRow(
    BuildContext context,
    DateTime date,
    _Day records,
    List<_MetricColumn> columns,
    Map<String, String> names,
  ) {
    final sources = records.synced.keys.map((k) => k.source).toSet();
    return Column(
      key: ValueKey(date),
      children: [
        if (sources.isNotEmpty)
          _row(
            _DateLabel(date),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final source in sources) ...[
                  if (names[source] case final name?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 10, 10, 0),
                      child: Text(
                        name,
                        style: TextStyle(color: PulseColors.mutedOf(context), fontSize: 12),
                      ),
                    ),
                  _cells(columns, (c) {
                    // 缺测保留原列。来自其他设备或使用不同单位的样本不能拼成一条曲线。
                    final cells = records.synced.entries.where(
                      (e) => e.key.source == source && e.key.metric == c.code,
                    );
                    if (cells.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.only(left: 8, top: 15),
                        child: Text('—', style: TextStyle(color: PulseColors.subtleOf(context))),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final e in cells)
                          VitalDayTile(
                            key: ValueKey(e.key),
                            day: e.key,
                            samples: e.value,
                            sourceName: names[source],
                          ),
                      ],
                    );
                  }),
                ],
              ],
            ),
          ),
        if (records.other.isNotEmpty)
          _row(
            sources.isEmpty ? _DateLabel(date) : const SizedBox.shrink(),
            Column(children: records.other),
          ),
      ],
    );
  }

  Map<DateTime, _Day> _buildDays(BuildContext context, WidgetRef ref, List<VitalRecord> rows) {
    final bpByGroup = {for (final g in groupBloodPressures(rows)) g.groupId: g};
    final seenGroups = <String>{};
    final groups = groupSyncedVitals(rows);
    final days = <DateTime, _Day>{};
    int count = 0;
    for (final r in rows) {
      if (count == 30) break;
      final key = syncedVitalDay(r);
      if (key != null && groups[key]!.first.id != r.id) continue;
      final bp = bpByGroup[r.measurementGroupId];
      if (bp != null && !seenGroups.add(bp.groupId)) continue;
      final time = vitalLocalTime(r);
      final date = DateTime.utc(time.year, time.month, time.day);
      final day = days.putIfAbsent(date, _Day.new);
      count++;
      if (key != null) {
        day.synced[key] = groups[key]!;
        continue;
      }

      final clock = DateFormat('HH:mm').format(time);
      if (bp != null) {
        final value = '血压 · ${bp.systolic.round()}/${bp.diastolic.round()} mmHg';
        day.other.add(
          RecordListTile(
            titleMaxLines: 2,
            dismissKey: ValueKey('bp_${bp.groupId}'),
            leading: const Icon(Icons.favorite_rounded, color: PulseColors.vitals, size: 21),
            title: value,
            subtitle: clock,
            onDismissed: () {
              final repo = ref.read(vitalsRepositoryProvider);
              repo?.softDeleteBloodPressureGroup(bp.groupId);
              showUndoSnackBar(
                context,
                message: '已删除 $value',
                onUndo: () => repo?.restoreBloodPressureGroup(bp.groupId),
              );
            },
          ),
        );
        continue;
      }

      final metric = VitalMetricKind.tryFromCode(r.metricType);
      String? mealState;
      if (r.contextJson != null && r.contextJson!.isNotEmpty) {
        try {
          final m = jsonDecode(r.contextJson!) as Map<String, dynamic>;
          mealState = m['meal_state'] as String?;
        } catch (_) {}
      }
      day.other.add(
        RecordListTile(
          titleMaxLines: 2,
          dismissKey: ValueKey('vital_${r.id}'),
          leading: Icon(
            metric?.icon ?? Icons.favorite_rounded,
            color: vitalAccent(r.metricType),
            size: 21,
          ),
          title: '${metric?.label ?? r.metricType} · ${vitalReading(r)}',
          subtitle: [clock, if (mealState != null && mealState.isNotEmpty) mealState].join(' · '),
          onDismissed: () => dismissVital(context, ref, r),
        ),
      );
    }
    return days;
  }
}

class _ColumnTitle extends StatelessWidget {
  const _ColumnTitle(this.title, {this.icon, this.color, this.inset = 8});
  final String title;
  final IconData? icon;
  final Color? color;
  final double inset;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: inset, right: 6),
      child: FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, color: color, size: 16), const SizedBox(width: 5)],
            Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: PulseColors.mutedOf(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateLabel extends StatelessWidget {
  const _DateLabel(this.date);
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final daysAgo = DateTime.utc(now.year, now.month, now.day).difference(date).inDays;
    final title = switch (daysAgo) {
      0 => '今天',
      1 => '昨天',
      _ => '周${'一二三四五六日'[date.weekday - 1]}',
    };
    final stamp = DateFormat(date.year == now.year ? 'MM/dd' : 'yy/MM/dd').format(date);
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 3),
      child: FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: PulseColors.inkOf(context),
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              stamp,
              style: TextStyle(
                color: PulseColors.mutedOf(context),
                fontSize: 12,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
