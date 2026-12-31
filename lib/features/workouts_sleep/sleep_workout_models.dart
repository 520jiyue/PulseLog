import '../../core/calendar_days.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';

/// 睡眠类型（主睡眠与午睡分离统计）。
enum SleepType {
  main('main', '主睡眠'),
  nap('nap', '午睡/小憩');

  const SleepType(this.code, this.label);

  final String code;
  final String label;

  static SleepType fromCode(String code) =>
      code == 'nap' ? SleepType.nap : SleepType.main;
}

/// 运动类型字典。
enum WorkoutActivityType {
  running('running', '跑步', Icons.directions_run),
  walking('walking', '步行', Icons.directions_walk),
  cycling('cycling', '骑行', Icons.directions_bike),
  swimming('swimming', '游泳', Icons.pool),
  strength('strength', '力量训练', Icons.fitness_center),
  yoga('yoga', '瑜伽/拉伸', Icons.self_improvement),
  hiking('hiking', '徒步', Icons.terrain_outlined),
  ball('ball', '球类', Icons.sports_basketball_outlined),
  other('other', '其他运动', Icons.sports_outlined);

  const WorkoutActivityType(this.code, this.label, this.icon);

  final String code;
  final String label;
  final IconData icon;

  static WorkoutActivityType fromCode(String code) =>
      WorkoutActivityType.values.firstWhere(
        (e) => e.code == code,
        orElse: () => WorkoutActivityType.other,
      );
}

/// 按醒来地时区计算的归日日期（年/月/日 00:00）。
DateTime sleepWakeLocalDate(SleepSession session) {
  final wakeLocal = DateTime.fromMillisecondsSinceEpoch(
    session.endAt,
    isUtc: true,
  ).add(Duration(minutes: session.endOffsetMinutes));
  return DateTime(wakeLocal.year, wakeLocal.month, wakeLocal.day);
}

/// 运动开始时的当地时间。
DateTime workoutStartLocal(WorkoutRecord record) {
  return DateTime.fromMillisecondsSinceEpoch(
    record.startAt,
    isUtc: true,
  ).add(Duration(minutes: record.tzOffsetMinutes));
}

/// 近 7 天主睡眠平均分钟数（不包含午睡）。
double? averageMainSleepMinutes(
  List<SleepSession> sessions, {
  required DateTime nowLocal,
  int days = 7,
}) {
  final nights = dailyTotals(
    nowLocal,
    sessions.where((s) => s.sleepType == SleepType.main.code).toList(),
    sleepWakeLocalDate,
    (s) => s.totalMinutes,
    days: days,
  ).whereType<int>().toList();
  if (nights.isEmpty) return null;
  return nights.reduce((a, b) => a + b) / nights.length;
}

/// 以记录所在地的自然日对齐，最后一天为所选日期。
List<double> workoutMinutesByDay(List<WorkoutRecord> records, DateTime end) {
  final days = List<double>.filled(7, 0);
  final last = DateTime.utc(end.year, end.month, end.day);
  for (final row in records) {
    final start = workoutStartLocal(row);
    final index =
        6 -
        last
            .difference(DateTime.utc(start.year, start.month, start.day))
            .inDays;
    if (index >= 0 && index < 7) days[index] += row.durationSeconds / 60;
  }
  return days;
}

/// 运动周期聚合摘要。
class WorkoutSummary {
  const WorkoutSummary({
    required this.count,
    required this.totalSeconds,
    required this.totalDistanceMeters,
    required this.totalCaloriesKcal,
  });

  final int count;
  final int totalSeconds;
  final double totalDistanceMeters;
  final double totalCaloriesKcal;

  int get totalMinutes => (totalSeconds / 60).round();
}

WorkoutSummary summarizeWorkouts(
  List<WorkoutRecord> records, {
  required DateTime nowLocal,
  int days = 7,
}) {
  final cutoff = DateTime(
    nowLocal.year,
    nowLocal.month,
    nowLocal.day - days + 1,
  );
  final next = DateTime(nowLocal.year, nowLocal.month, nowLocal.day + 1);
  var count = 0;
  var seconds = 0;
  var distance = 0.0;
  var calories = 0.0;

  for (final r in records) {
    final d = workoutStartLocal(r);
    final date = DateTime(d.year, d.month, d.day);
    if (date.isBefore(cutoff) || !date.isBefore(next)) continue;
    count++;
    seconds += r.durationSeconds;
    distance += r.distanceMeters ?? 0;
    calories += r.caloriesKcal ?? 0;
  }

  return WorkoutSummary(
    count: count,
    totalSeconds: seconds,
    totalDistanceMeters: distance,
    totalCaloriesKcal: calories,
  );
}

String formatMinutesHm(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m 分钟';
  if (m == 0) return '$h 小时';
  return '$h 小时 $m 分';
}
