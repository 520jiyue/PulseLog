import '../../../core/database/app_database.dart';
import '../../daily_habits/daily_habits_repository.dart';
import '../../workouts_sleep/sleep_workout_models.dart';
import 'agent_policy.dart';

/// Only numeric aggregates and local dates may cross this boundary.
/// No notes, meal descriptions, profile, vitals, medical records or blobs.
abstract final class DailyContextBuilder {
  static String buildSystemPrompt({
    required bool shareDailySummary,
    required DateTime nowLocal,
    AgentPlan? plan,
    bool enableTools = false,
    List<WaterLog> waterLogs = const [],
    int waterGoalMl = DailyHabitsRepository.defaultWaterGoalMl,
    List<MealLog> mealLogs = const [],
    List<SleepSession> sleepSessions = const [],
    List<WorkoutRecord> workouts = const [],
  }) {
    final buf = StringBuffer(AgentPlan.role)
      ..writeln('本地时间 ${nowLocal.toIso8601String()}，时区偏移 ${nowLocal.timeZoneOffset.inMinutes} 分钟。')
      ..writeln(plan?.mayDraft == true ? AgentPlan.recording : AgentPlan.conversation);
    if (enableTools) buf.writeln(AgentPlan.tools);
    if (!shareDailySummary) {
      return (buf..writeln('自动摘要已关闭。若需要个人记录，请用户自行提供或在 AI 设置中开启摘要。')).toString();
    }
    final topics = plan?.topics ?? DailyTopic.values.toSet();
    if (topics.isEmpty) return buf.toString();

    buf.writeln('近 7 天日常汇总（不含病历/检验/用药）。只提供本轮相关指标。缺失不是零，部分记录不能当作全天总量，今天尚未结束。');
    final water = topics.contains(DailyTopic.water);
    final meals = topics.contains(DailyTopic.meals);
    final sleep = topics.contains(DailyTopic.sleep);
    final exercise = topics.contains(DailyTopic.workouts);
    if (water) buf.writeln('今日饮水目标 $waterGoalMl ml（个人设置）');
    var nights = 0;
    for (var i = 6; i >= 0; i--) {
      final day = DateTime(nowLocal.year, nowLocal.month, nowLocal.day - i);
      final fields = <String>[];
      if (water) {
        final ml = sumWaterForDay(waterLogs, day);
        if (ml > 0) fields.add('饮水 $ml ml');
      }
      if (meals) {
        final rows = summarizeMealsForDay(mealLogs, day).meals;
        if (rows.isNotEmpty) {
          fields.add('${rows.length} 餐');
          void sum(String name, String unit, double? Function(MealLog) get) {
            final values = rows
                .map(get)
                .whereType<double>()
                .where((v) => v.isFinite && v >= 0)
                .toList();
            if (values.isEmpty) return;
            final subtotal = values.reduce((a, b) => a + b).toStringAsFixed(unit == 'kcal' ? 0 : 1);
            final coverage = values.length == rows.length
                ? ''
                : '（仅 ${values.length}/${rows.length} 餐）';
            fields.add('$name $subtotal $unit$coverage');
          }

          sum('热量', 'kcal', (m) => m.caloriesKcal);
          sum('蛋白质', 'g', (m) => m.proteinG);
          sum('碳水', 'g', (m) => m.carbsG);
          sum('脂肪', 'g', (m) => m.fatG);
        }
      }
      if (sleep) {
        final minutes = averageMainSleepMinutes(sleepSessions, nowLocal: day, days: 1);
        if (minutes != null) {
          fields.add('主睡眠 ${formatMinutesHm(minutes.round())}');
          nights++;
        }
      }
      if (exercise) {
        final activity = summarizeWorkouts(workouts, nowLocal: day, days: 1);
        if (activity.count > 0) {
          fields.add('运动 ${activity.count} 次 ${activity.totalMinutes} 分钟');
          if (activity.totalDistanceMeters > 0) {
            fields.add('已知里程 ${(activity.totalDistanceMeters / 1000).toStringAsFixed(2)} km');
          }
        }
      }
      buf.writeln(
        '${day.year}-${day.month}-${day.day} ${fields.isEmpty ? "无相关记录" : fields.join("，")}',
      );
    }
    if (sleep) {
      final avg = averageMainSleepMinutes(sleepSessions, nowLocal: nowLocal);
      if (avg != null) buf.writeln('主睡眠按醒来日，不含午睡，$nights 天有记录，均值 ${formatMinutesHm(avg.round())}');
    }
    if (exercise) {
      final weekly = summarizeWorkouts(workouts, nowLocal: nowLocal);
      if (weekly.count > 0) buf.writeln('近 7 天已记录运动 ${weekly.count} 次，共 ${weekly.totalMinutes} 分钟');
    }
    return buf.toString();
  }
}
