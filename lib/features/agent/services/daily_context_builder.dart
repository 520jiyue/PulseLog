import '../../../core/database/app_database.dart';
import '../../daily_habits/daily_habits_repository.dart';
import '../../workouts_sleep/sleep_workout_models.dart';

/// 严格隔离的日常聚合上下文构建器：
/// **代码层硬性保证绝不读取/发送病历、检验报告、附件、用药与过敏史**。
abstract final class DailyContextBuilder {
  static String buildSystemPrompt({
    required bool shareDailySummary,
    required DateTime nowLocal,
    List<WaterLog> waterLogs = const [],
    int waterGoalMl = DailyHabitsRepository.defaultWaterGoalMl,
    List<MealLog> mealLogs = const [],
    List<SleepSession> sleepSessions = const [],
    List<WorkoutRecord> workouts = const [],
  }) {
    final buf = StringBuffer()
      ..writeln('你是 PulseLog 应用里的 Muse 风格个人日常健康助手，语气自然、简洁、温和、克制。')
      ..writeln(
        '当前本地时间：${nowLocal.toIso8601String()}（时区偏移 ${nowLocal.timeZoneOffset.inMinutes} 分钟）。',
      )
      ..writeln('安全原则：所有营养热量与宏量元素仅为 AI 估算，仅供参考，不构成医疗诊断；严禁声称已写入数据库，必须让用户在草稿卡上确认。')
      ..writeln()
      ..writeln('【输出协议（必须严格遵守）】')
      ..writeln('分析餐食照片时，即使日期未知也生成 meal 草稿，餐次不明用 unknown。日期由应用追问和处理。')
      ..writeln('请仅返回一个 JSON 对象（不要有多余说明文字），格式如下：')
      ..writeln('''
{
  "reply": "给用户的自然语言简短回复（中文）",
  "actions": [
    // 若用户需要记录数据（拍照餐食/说吃了什么/喝水/运动/体征），填入 0 个或多个动作对象：
    {
      "kind": "meal",
      "meal_type": "breakfast | lunch | dinner | snack | unknown",
      "summary": "简短菜品名称",
      "items": [{"name": "米饭", "portion": "约150g", "calories_kcal": 175}],
      "calories_kcal": 520,
      "protein_g": 28,
      "carbs_g": 55,
      "fat_g": 18,
      "note": "AI 估算"
    }
    // 或 {"kind": "water", "amount_ml": 350, "drink_type": "water | tea | coffee | other"}
    // 或 {"kind": "workout", "activity_type": "running | walking | cycling | strength | swimming | other", "duration_minutes": 30, "distance_meters": 5000, "calories_kcal": 320}
    // 或 {"kind": "vital", "metric_type": "weight | height | resting_hr | spo2 | blood_glucose | temperature | blood_pressure", "value": 68.5, "unit": "kg", "secondary_value": null}
  ]
}''')
      ..writeln('如果用户只是聊天/提问复盘而不需要记录数据，请将 "actions" 设为空数组 []。');

    if (shareDailySummary) {
      final daily = <String>[];
      for (var i = 6; i >= 0; i--) {
        final day = DateTime(nowLocal.year, nowLocal.month, nowLocal.day - i);
        final water = sumWaterForDay(waterLogs, day);
        final meals = summarizeMealsForDay(mealLogs, day);
        final amount = water == 0 ? '无记录' : '$water ml';
        final food = meals.meals.isEmpty
            ? '无记录'
            : '${meals.meals.length}餐${meals.hasCalories ? "，已知${meals.totalCalories.round()} kcal" : ""}';
        daily.add('${day.month}/${day.day} 饮水$amount，饮食$food');
      }
      final todayWater = sumWaterForDay(waterLogs, nowLocal);
      final todayMeals = summarizeMealsForDay(mealLogs, nowLocal);
      final avgSleep = averageMainSleepMinutes(sleepSessions, nowLocal: nowLocal);
      final weeklyWorkouts = summarizeWorkouts(workouts, nowLocal: nowLocal);

      buf
        ..writeln()
        ..writeln('【近期 7 天日常聚合摘要（仅含脱敏汇总，不含病历/检验/用药）】')
        ..writeln(daily.join('\n'))
        ..writeln('- 今日饮水：${todayWater == 0 ? "无记录" : "$todayWater ml"} / 目标 $waterGoalMl ml')
        ..writeln(
          '- 今日饮食：${todayMeals.meals.length} 餐'
          '${todayMeals.hasCalories ? '，已知热量合计 ${todayMeals.totalCalories.round()} kcal' : ''}',
        )
        ..writeln('- 近 7 天主睡眠均值：${avgSleep == null ? '暂无数据' : formatMinutesHm(avgSleep.round())}')
        ..writeln(
          '- 近 7 天运动：${weeklyWorkouts.count} 次，共 ${weeklyWorkouts.totalMinutes} 分钟，'
          '${(weeklyWorkouts.totalDistanceMeters / 1000).toStringAsFixed(1)} km，'
          '约 ${weeklyWorkouts.totalCaloriesKcal.round()} kcal',
        );
    }

    return buf.toString();
  }
}
