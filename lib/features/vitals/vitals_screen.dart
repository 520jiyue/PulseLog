import 'blood_pressure.dart';
import '../../core/widgets/scene_art.dart';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../medical_records/lab_reports/lab_report_detail_screen.dart';
import '../medical_records/lab_reports/lab_report_form_screen.dart';
import '../medical_records/lab_reports/lab_report_repository.dart';
import 'vital_form_screen.dart';
import 'recent_vital_feed.dart';
import 'vital_scene.dart';
import 'weight_trace.dart';
import 'vital_models.dart';

/// 体征与检验页（Tab 2）：Apple Health 式大数值标题 + 鲜活渐变折线图 + 分组列表。
class VitalsScreen extends ConsumerStatefulWidget {
  const VitalsScreen({super.key, this.initialSection = 0});
  final int initialSection;

  @override
  ConsumerState<VitalsScreen> createState() => _VitalsScreenState();
}

class _VitalsScreenState extends ConsumerState<VitalsScreen> {
  late int _section = widget.initialSection;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: pulseTabAppBar(
        context,
        title: const Text('体征'),
        action: _section == 0 && ref.watch(selectedMetricProvider) == VitalMetricKind.dailyMinHr
            ? null
            : PulseAddButton(
                accent: _section == 0 ? PulseColors.vitalsHeroStart : PulseColors.waterDeep,
                onPressed: () {
                  if (_section == 0) {
                    final current = ref.read(selectedMetricProvider);
                    Navigator.of(context).push(
                      PulsePageRoute<void>(builder: (_) => VitalFormScreen(initialMetric: current)),
                    );
                  } else {
                    Navigator.of(context)
                        .push(PulsePageRoute<void>(builder: (_) => const LabReportFormScreen()));
                  }
                },
                label: _section == 0 ? '记体征' : '记检验',
              ),
      ),
      body: Column(
        children: [
          Padding(
            padding: PulseLayout.tabInsets,
            child: SizedBox(
              height: 48,
              child: PillSegmentBar<int>(
                items: const [(0, '基础体征'), (1, '检验报告')],
                selected: _section,
                onSelected: (v) => setState(() => _section = v),
              ),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: PulseMotion.durationOf(context, PulseMotion.normal),
              switchInCurve: PulseMotion.smooth,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.025),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: _section == 0
                  ? const _VitalsTab(key: ValueKey('vitals_sec_0'))
                  : const _LabReportsTab(key: ValueKey('vitals_sec_1')),
            ),
          ),
        ],
      ),
    );
  }
}

class _VitalsTab extends ConsumerStatefulWidget {
  const _VitalsTab({super.key});
  @override
  ConsumerState<_VitalsTab> createState() => _VitalsTabState();
}

class _VitalsTabState extends ConsumerState<_VitalsTab> {
  final _cursor = ValueNotifier<int?>(null);
  @override
  void dispose() {
    _cursor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vitalsAsync = ref.watch(metricVitalsProvider);
    ref.listen(metricVitalsProvider, (_, next) {
      if (!next.isLoading) _cursor.value = null;
    });

    final selectedMetric = ref.watch(selectedMetricProvider);
    final timeRange = ref.watch(selectedTimeRangeProvider);
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);

    final rows = vitalsAsync.isLoading
        ? const <VitalRecord>[]
        : vitalsAsync.value ?? const <VitalRecord>[];
    late final weights = rows
        .where((r) => r.metricType == 'weight')
        .map(
          (r) => WeightSample(
            recordedAtMs: r.recordedAt,
            tzOffsetMinutes: r.tzOffsetMinutes,
            weightKg: r.valueNum,
          ),
        )
        .toList();
    late final heights = rows
        .where((r) => r.metricType == 'height')
        .map((r) => HeightSample(recordedAtMs: r.recordedAt, heightCm: r.valueNum))
        .toList();
    final bmiSeries = selectedMetric == VitalMetricKind.bmi
        ? computeHistoricalBmi(weights: weights, heights: heights)
        : const <BmiPoint>[];
    final bpGroups = selectedMetric == VitalMetricKind.bloodPressure
        ? groupBloodPressures(rows)
        : const <BloodPressureGroup>[];

    final cutoff = timeRange.cutoffFrom(DateTime.now())?.toUtc().millisecondsSinceEpoch;
    final chartPoints = _buildChartPoints(
      metric: selectedMetric,
      rows: rows,
      bmiSeries: bmiSeries,
      bpGroups: bpGroups,
      cutoffMs: cutoff,
    );
    final displayPoints = downsamplePoints(chartPoints, maxPoints: 60);
    return ListView(
      scrollCacheExtent: const ScrollCacheExtent.pixels(56),
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 130),
      children: [
        PillFilterStrip<VitalMetricKind>(
          items: [for (final k in VitalMetricKind.values) (k, k.label)],
          selected: selectedMetric,
          onSelected: (k) => ref.read(selectedMetricProvider.notifier).select(k),
        ),
        const SizedBox(height: 12),
        BentoCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ValueListenableBuilder<int?>(
                valueListenable: _cursor,
                builder: (context, index, _) {
                  final inspecting =
                      selectedMetric == VitalMetricKind.weight &&
                      index != null &&
                      index < displayPoints.length;
                  final point = inspecting ? displayPoints[index] : chartPoints.lastOrNull;
                  return _VitalHeadline(
                    key: ValueKey(selectedMetric),
                    metric: selectedMetric,
                    point: point,
                    delta: point == null || chartPoints.length < 2
                        ? null
                        : point.value - chartPoints.first.value,
                    reset: inspecting ? () => _cursor.value = null : null,
                  );
                },
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  children: [
                    PillSegmentBar<TimeRange>(
                      items: [for (final r in TimeRange.values) (r, r.label)],
                      selected: timeRange,
                      onSelected: (r) => ref.read(selectedTimeRangeProvider.notifier).select(r),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 184,
                      child: vitalsAsync.isLoading
                          ? const SizedBox.shrink()
                          : vitalsAsync.hasError
                          ? const Center(child: Text('无法加载体征'))
                          : displayPoints.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(selectedMetric.icon, size: 36, color: muted),
                                  const SizedBox(height: 8),
                                  Text(
                                    selectedMetric == VitalMetricKind.bmi
                                        ? '记录身高和体重后可查看 BMI'
                                        : '这段时间暂无记录',
                                    style: TextStyle(color: muted, fontSize: 13),
                                  ),
                                ],
                              ),
                            )
                          : ChartReveal(
                              key: ValueKey((selectedMetric, timeRange)),
                              insets: selectedMetric == VitalMetricKind.weight
                                  ? EdgeInsets.zero
                                  : null,
                              child: selectedMetric == VitalMetricKind.weight
                                  ? WeightTrace(points: displayPoints, selection: _cursor)
                                  : _TrendLineChart(metric: selectedMetric, points: displayPoints),
                            ),
                    ),
                    if (selectedMetric == VitalMetricKind.bloodPressure && chartPoints.isNotEmpty)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final (label, tint) in [
                            ('收缩压', PulseColors.vitals),
                            ('舒张压', PulseColors.water),
                          ]) ...[
                            Icon(Icons.circle, size: 9, color: tint),
                            const SizedBox(width: 5),
                            Text(label, style: TextStyle(fontSize: 12, color: muted)),
                            const SizedBox(width: 12),
                          ],
                        ],
                      ),
                    if (chartPoints.isNotEmpty) ...[
                      Divider(height: 26, color: PulseColors.hairlineOf(context)),
                      Row(
                        children: [
                          for (final (name, number) in [
                            (
                              selectedMetric == VitalMetricKind.bloodPressure ? '收缩压最低' : '最低',
                              _stat(chartPoints, selectedMetric, (a, b) => a < b ? a : b),
                            ),
                            (
                              selectedMetric == VitalMetricKind.bloodPressure ? '收缩压最高' : '最高',
                              _stat(chartPoints, selectedMetric, (a, b) => a > b ? a : b),
                            ),
                            ('记录数', '${chartPoints.length} 次'),
                          ])
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name, style: TextStyle(fontSize: 12, color: muted)),
                                  const SizedBox(height: 3),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      number,
                                      style: TextStyle(
                                        fontSize: 16,
                                        color: ink,
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const RecentVitalFeed(),
      ],
    );
  }

  // 血压分量不跨测量配对。区间仅展示收缩压的范围。
  String _stat(
    List<TrendPoint> points,
    VitalMetricKind kind,
    double Function(double, double) reduce,
  ) => points.map((p) => p.value).reduce(reduce).toStringAsFixed(kind.decimalPlaces);

  List<TrendPoint> _buildChartPoints({
    required VitalMetricKind metric,
    required List<VitalRecord> rows,
    required List<BmiPoint> bmiSeries,
    required List<BloodPressureGroup> bpGroups,
    required int? cutoffMs,
  }) {
    final points = <TrendPoint>[];
    if (metric == VitalMetricKind.bmi) {
      for (final b in bmiSeries) {
        if (cutoffMs != null && b.recordedAtMs < cutoffMs) continue;
        points.add(
          TrendPoint(timestampMs: b.recordedAtMs, tzOffsetMinutes: b.tzOffsetMinutes, value: b.bmi),
        );
      }
    } else if (metric == VitalMetricKind.bloodPressure) {
      for (final bp in bpGroups) {
        if (cutoffMs != null && bp.recordedAtMs < cutoffMs) continue;
        points.add(
          TrendPoint(
            timestampMs: bp.recordedAtMs,
            tzOffsetMinutes: bp.tzOffsetMinutes,
            value: bp.systolic,
            secondaryValue: bp.diastolic,
          ),
        );
      }
    } else {
      for (final r in rows) {
        if (r.metricType != metric.code) continue;
        if (cutoffMs != null && r.recordedAt < cutoffMs) continue;
        points.add(
          TrendPoint(
            timestampMs: r.recordedAt,
            tzOffsetMinutes: r.tzOffsetMinutes,
            value: r.valueNum,
            sourceId: r.sourceId,
          ),
        );
      }
    }
    // 体征和分组已按时间降序查询，BMI 序列按时间升序生成。
    return metric == VitalMetricKind.bmi ? points : points.reversed.toList();
  }
}

class _VitalHeadline extends StatelessWidget {
  const _VitalHeadline({
    super.key,
    required this.metric,
    required this.point,
    required this.delta,
    this.reset,
  });
  final VitalMetricKind metric;
  final TrendPoint? point;
  final double? delta;
  final VoidCallback? reset;

  @override
  Widget build(BuildContext context) {
    final p = point;
    final bp = metric == VitalMetricKind.bloodPressure;
    final value = p == null
        ? '—'
        : bp
        ? '${p.value.round()}/${p.secondaryValue!.round()}'
        : p.value.toStringAsFixed(metric.decimalPlaces);
    final change = delta;
    return VitalScene(
      metric: metric,
      kg: p?.value,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 14, 14),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: .64,
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 36,
                  child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Icon(metric.icon, size: 18, color: const Color(0xffffdcad)),
                        const SizedBox(width: 6),
                        Text(
                          metric.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (reset != null) ...[
                          const SizedBox(width: 10),
                          GestureDetector(
                            key: const ValueKey('weight-latest'),
                            behavior: HitTestBehavior.opaque,
                            onTap: reset,
                            child: Semantics(
                              button: true,
                              label: '回到最新记录',
                              excludeSemantics: true,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: .19),
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.restore_rounded, color: Colors.white, size: 15),
                                    SizedBox(width: 3),
                                    Text(
                                      '最新',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 52,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        text: value,
                        children: [
                          TextSpan(
                            text: ' ${metric.unit}',
                            style: const TextStyle(
                              fontSize: 16,
                              color: Color(0xffffdfdf),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      style: const TextStyle(
                        fontSize: 38,
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                SizedBox(
                  height: 20,
                  child: FittedBox(
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        if (p != null)
                          Text(
                            DateFormat(
                              p.localDateTime.year == DateTime.now().year
                                  ? 'M/d  HH:mm'
                                  : 'yy/M/d  HH:mm',
                            ).format(p.localDateTime),
                            style: const TextStyle(color: Colors.white, fontSize: 13),
                          ),
                        if (change != null && !bp) ...[
                          const SizedBox(width: 14),
                          Tooltip(
                            message: '与区间首次记录相比',
                            child: Row(
                              children: [
                                Icon(
                                  change == 0
                                      ? Icons.trending_flat_rounded
                                      : change > 0
                                      ? Icons.north_east_rounded
                                      : Icons.south_east_rounded,
                                  color: const Color(0xffffdfb0),
                                  size: 15,
                                ),
                                Text(
                                  ' ${change.abs().toStringAsFixed(metric.decimalPlaces)}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TrendLineChart extends StatelessWidget {
  const _TrendLineChart({required this.metric, required this.points});

  final VitalMetricKind metric;
  final List<TrendPoint> points;

  @override
  Widget build(BuildContext context) {
    final muted = PulseColors.mutedOf(context);
    final hairline = PulseColors.hairlineOf(context);
    final ink = PulseColors.inkOf(context);

    final primarySpots = <FlSpot>[];
    final secondarySpots = <FlSpot>[];
    for (var i = 0; i < points.length; i++) {
      primarySpots.add(FlSpot(i.toDouble(), points[i].value));
      if (points[i].secondaryValue != null) {
        secondarySpots.add(FlSpot(i.toDouble(), points[i].secondaryValue!));
      }
    }

    final labelIndices = <int>{};
    if (points.length <= 4) {
      for (var i = 0; i < points.length; i++) {
        labelIndices.add(i);
      }
    } else {
      labelIndices.add(0);
      labelIndices.add((points.length - 1) ~/ 3);
      labelIndices.add(((points.length - 1) * 2) ~/ 3);
      labelIndices.add(points.length - 1);
    }

    return LineChart(
      LineChartData(
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: hairline, strokeWidth: 0.9, dashArray: const [4, 4]),
        ),
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipColor: (_) => ink,
            getTooltipItems: (touchedSpots) => touchedSpots.map((spot) {
              final idx = spot.x.round().clamp(0, points.length - 1);
              final d = DateFormat('M/d').format(points[idx].localDateTime);
              return LineTooltipItem(
                '$d · ${spot.y.toStringAsFixed(metric.decimalPlaces)}',
                TextStyle(
                  color: PulseColors.surfaceOf(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              );
            }).toList(),
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (v, _) => Text(
                v.toStringAsFixed(metric.decimalPlaces),
                style: TextStyle(fontSize: 11, color: muted),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              reservedSize: 28,
              getTitlesWidget: (v, _) {
                final idx = v.round();
                if ((v - idx).abs() > 0.01 || !labelIndices.contains(idx)) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    DateFormat('M/d').format(points[idx].localDateTime),
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: primarySpots,
            isCurved: false,
            curveSmoothness: 0.35,
            gradient: const LinearGradient(colors: [PulseColors.vitals, PulseColors.vitalsLight]),
            barWidth: 3.2,
            isStrokeCapRound: true,
            dotData: FlDotData(
              show: points.length <= 16,
              getDotPainter: (_, _, _, _) => FlDotCirclePainter(
                radius: 4,
                color: Colors.white,
                strokeWidth: 2.5,
                strokeColor: PulseColors.vitals,
              ),
            ),
            belowBarData: BarAreaData(
              show: secondarySpots.isEmpty,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  PulseColors.vitals.withValues(alpha: 0.24),
                  PulseColors.vitals.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          if (secondarySpots.isNotEmpty)
            LineChartBarData(
              spots: secondarySpots,
              isCurved: false,
              curveSmoothness: 0.35,
              color: PulseColors.water,
              barWidth: 2.8,
              isStrokeCapRound: true,
              dotData: FlDotData(show: points.length <= 16),
            ),
        ],
      ),
    );
  }
}

class _LabReportsTab extends ConsumerWidget {
  const _LabReportsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reportsAsync = ref.watch(allLabReportsStreamProvider);
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);

    return reportsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('加载检验报告失败：$e')),
      data: (reports) {
        if (reports.isEmpty) {
          return const Center(
            child: SingleChildScrollView(
              child: PulseEmptyState(
                icon: Icons.biotech_rounded,
                accentColor: PulseColors.vitals,
                title: '暂无检验报告',
                subtitle: '可录入检验数值、文字和原报告参考范围',
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 130),
          children: [
            SectionTitle(
              title: '共 ${reports.length} 份报告',
              trailing: Text(
                '${reports.fold<int>(0, (sum, item) => sum + item.resultCount)} 项检验',
                style: TextStyle(color: muted),
              ),
            ),
            GroupedListCard(
              dividerIndent: 62,
              children: [
                for (final LabReportSummary item in reports)
                  InkWell(
                    onTap: () => Navigator.of(context).push(
                      PulsePageRoute<void>(builder: (_) => LabReportDetailScreen(summary: item)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      child: Row(
                        children: [
                          SolidIconBadge(
                            icon: Icons.biotech_rounded,
                            startColor: item.abnormalCount > 0
                                ? PulseColors.danger
                                : PulseColors.workout,
                            endColor: item.abnormalCount > 0
                                ? PulseColors.vitalsLight
                                : PulseColors.workoutLight,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.report.title,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: ink,
                                  ),
                                ),
                                Text(
                                  [
                                    DateFormat('yyyy-MM-dd').format(item.localDateTime),
                                    if (item.report.hospital.isNotEmpty) item.report.hospital,
                                    '${item.resultCount} 项',
                                    if (item.abnormalCount > 0) '${item.abnormalCount} 项异常',
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: muted),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: PulseColors.subtleOf(context),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
