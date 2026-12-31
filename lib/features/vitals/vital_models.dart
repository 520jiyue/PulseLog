import 'package:material_ui/material_ui.dart';

/// 时间窗口筛选枚举。
enum TimeRange {
  d7('7天', Duration(days: 7)),
  d30('30天', Duration(days: 30)),
  d90('90天', Duration(days: 90)),
  y1('1年', Duration(days: 365)),
  all('全部', null);

  const TimeRange(this.label, this.duration);

  final String label;
  final Duration? duration;

  DateTime? cutoffFrom(DateTime now) =>
      duration == null ? null : now.subtract(duration!);
}

/// 趋势图展示用的归一化体征/指标。
enum VitalMetricKind {
  weight('weight', '体重', 'kg', 1, Icons.monitor_weight_outlined),
  height('height', '身高', 'cm', 1, Icons.height),
  bmi('bmi', 'BMI', 'kg/m²', 1, Icons.accessibility_new_outlined),
  bloodPressure('blood_pressure', '血压', 'mmHg', 0, Icons.favorite_outline),
  restingHr('resting_hr', '静息心率', 'bpm', 0, Icons.monitor_heart_outlined),
  dailyMinHr('daily_min_hr', '每日最低心率', 'bpm', 0, Icons.monitor_heart_outlined),
  spo2('spo2', '血氧', '%', 0, Icons.air_outlined),
  bloodGlucose('blood_glucose', '血糖', 'mmol/L', 1, Icons.bloodtype_outlined),
  temperature('temperature', '体温', '°C', 1, Icons.thermostat_outlined);

  const VitalMetricKind(
    this.code,
    this.label,
    this.unit,
    this.decimalPlaces,
    this.icon,
  );

  final String code;
  final String label;
  final String unit;
  final int decimalPlaces;
  final IconData icon;

  static VitalMetricKind? tryFromCode(String code) {
    for (final v in VitalMetricKind.values) {
      if (v.code == code) return v;
    }
    return null;
  }
}

/// 通用折线图数据点。
class TrendPoint {
  const TrendPoint({
    required this.timestampMs,
    required this.tzOffsetMinutes,
    required this.value,
    this.secondaryValue,
    this.label,
    this.sourceId,
  });

  final int timestampMs;
  final int tzOffsetMinutes;
  final double value;

  /// 例如血压舒张压（主值为收缩压）。
  final double? secondaryValue;
  final String? label;
  final String? sourceId;

  DateTime get localDateTime =>
      DateTime.fromMillisecondsSinceEpoch(timestampMs, isUtc: true)
          .add(Duration(minutes: tzOffsetMinutes));
}

/// 体重记录 + 当时已知身高计算得到的历史 BMI。
class BmiPoint {
  const BmiPoint({
    required this.recordedAtMs,
    required this.tzOffsetMinutes,
    required this.weightKg,
    required this.heightCm,
    required this.bmi,
  });

  final int recordedAtMs;
  final int tzOffsetMinutes;
  final double weightKg;
  final double heightCm;
  final double bmi;
}

/// 原始体征记录条目（按时间升序输入）。
class HeightSample {
  const HeightSample({required this.recordedAtMs, required this.heightCm});

  final int recordedAtMs;
  final double heightCm;
}

class WeightSample {
  const WeightSample({
    required this.recordedAtMs,
    required this.tzOffsetMinutes,
    required this.weightKg,
  });

  final int recordedAtMs;
  final int tzOffsetMinutes;
  final double weightKg;
}

/// 基于称重时刻已知的最近身高计算历史 BMI。
/// 若称重时刻之前没有任何身高记录（且无默认身高），则跳过而不强行推算。
List<BmiPoint> computeHistoricalBmi({
  required List<WeightSample> weights,
  required List<HeightSample> heights,
  double? fallbackDefaultHeightCm,
}) {
  final sortedWeights = [...weights]
    ..sort((a, b) => a.recordedAtMs.compareTo(b.recordedAtMs));
  final sortedHeights = [...heights]
    ..sort((a, b) => a.recordedAtMs.compareTo(b.recordedAtMs));

  final results = <BmiPoint>[];
  var hIdx = 0;
  double? lastKnownHeightCm;

  for (final w in sortedWeights) {
    while (hIdx < sortedHeights.length &&
        sortedHeights[hIdx].recordedAtMs <= w.recordedAtMs) {
      final candidate = sortedHeights[hIdx].heightCm;
      if (candidate > 0) {
        lastKnownHeightCm = candidate;
      }
      hIdx++;
    }

    final heightCm = lastKnownHeightCm ??
        ((fallbackDefaultHeightCm != null && fallbackDefaultHeightCm > 0)
            ? fallbackDefaultHeightCm
            : null);
    if (heightCm == null || heightCm <= 0 || w.weightKg <= 0) continue;

    final hM = heightCm / 100.0;
    final bmi = w.weightKg / (hM * hM);
    results.add(
      BmiPoint(
        recordedAtMs: w.recordedAtMs,
        tzOffsetMinutes: w.tzOffsetMinutes,
        weightKg: w.weightKg,
        heightCm: heightCm,
        bmi: double.parse(bmi.toStringAsFixed(1)),
      ),
    );
  }
  return results;
}

/// 长期曲线降采样（分桶保留每桶极值与首尾点，避免大量数据点拖慢图表渲染）。
List<TrendPoint> downsamplePoints(
  List<TrendPoint> points, {
  int maxPoints = 60,
}) {
  if (points.length <= maxPoints || maxPoints < 4) return points;

  final sorted = [...points]
    ..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
  final out = <TrendPoint>[sorted.first];

  final inner = sorted.sublist(1, sorted.length - 1);
  // 每桶最多取 min + max 两个点，因此桶数为 (maxPoints - 2) ~/ 2。
  final bucketCount = ((maxPoints - 2) ~/ 2).clamp(1, inner.length);
  final bucketSize = inner.length / bucketCount;

  for (var i = 0; i < bucketCount; i++) {
    final start = (i * bucketSize).floor();
    final end = ((i + 1) * bucketSize).floor().clamp(start + 1, inner.length);
    var minP = inner[start];
    var maxP = inner[start];
    for (var j = start + 1; j < end; j++) {
      final candidate = inner[j];
      if (candidate.value < minP.value) minP = candidate;
      if (candidate.value > maxP.value) maxP = candidate;
    }
    if (minP.timestampMs <= maxP.timestampMs) {
      out.add(minP);
      if (!identical(minP, maxP)) out.add(maxP);
    } else {
      out.add(maxP);
      if (!identical(minP, maxP)) out.add(minP);
    }
  }

  out.add(sorted.last);
  return out;
}

/// 成组血压读数。
class BloodPressureGroup {
  const BloodPressureGroup({
    required this.groupId,
    required this.recordedAtMs,
    required this.tzOffsetMinutes,
    required this.systolic,
    required this.diastolic,
    required this.sourceId,
    this.note = '',
  });

  final String groupId;
  final int recordedAtMs;
  final int tzOffsetMinutes;
  final double systolic;
  final double diastolic;
  final String sourceId;
  final String note;

  DateTime get localDateTime =>
      DateTime.fromMillisecondsSinceEpoch(recordedAtMs, isUtc: true)
          .add(Duration(minutes: tzOffsetMinutes));
}

/// 血糖测量场景选项。
abstract final class GlucoseContexts {
  static const fasting = '空腹';
  static const afterMeal2h = '餐后2小时';
  static const beforeMeal = '餐前';
  static const random = '随机';
  static const bedtime = '睡前';

  static const all = [fasting, afterMeal2h, beforeMeal, random, bedtime];
}
