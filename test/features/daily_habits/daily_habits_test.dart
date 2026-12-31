import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/features/daily_habits/daily_habits_repository.dart';

void main() {
  test('喝水打卡、每日目标与饮水汇总按本地日计算且写入 outbox', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final defaults = await ProfileRepository(db).ensureDefaults();
      final repo = DailyHabitsRepository(db);

      expect(await repo.getWaterGoalMl(), equals(2000));
      await repo.setWaterGoalMl(2500);
      expect(await repo.getWaterGoalMl(), equals(2500));

      final day1 = DateTime.utc(2026, 12, 29, 2, 0); // UTC+8 => 12-29 10:00
      final day2 = DateTime.utc(2026, 12, 28, 2, 0); // UTC+8 => 12-28 10:00

      await repo.recordWater(
        profileId: defaults.profileId,
        amountMl: 300,
        drinkType: DrinkType.water,
        recordedAt: day1,
        tzOffsetMinutes: 480,
      );
      final id2 = await repo.recordWater(
        profileId: defaults.profileId,
        amountMl: 250,
        drinkType: DrinkType.coffee,
        recordedAt: day1,
        tzOffsetMinutes: 480,
      );
      await repo.recordWater(
        profileId: defaults.profileId,
        amountMl: 500,
        recordedAt: day2,
        tzOffsetMinutes: 480,
      );

      var logs = await repo.watchWaterLogs(defaults.profileId).first;
      expect(sumWaterForDay(logs, DateTime(2026, 12, 29)), equals(550));
      expect(sumWaterForDay(logs, DateTime(2026, 12, 28)), equals(500));

      await repo.softDeleteWater(id2);
      logs = await repo.watchWaterLogs(defaults.profileId).first;
      expect(sumWaterForDay(logs, DateTime(2026, 12, 29)), equals(300));

      final outbox = await db.listPendingOutbox();
      expect(
        outbox.where((e) => e.entityTable == 'water_logs').length,
        equals(4), // 3 upsert + 1 delete
      );
    } finally {
      await db.close();
    }
  });

  test('饮食记录热量选填，当日汇总区分有无热量', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final defaults = await ProfileRepository(db).ensureDefaults();
      final repo = DailyHabitsRepository(db);
      final day = DateTime.utc(2026, 12, 29, 4, 0); // UTC+8 => 12-29 12:00

      await repo.recordMeal(
        profileId: defaults.profileId,
        mealType: MealType.breakfast,
        summary: '豆浆 + 鸡蛋',
        recordedAt: day,
        tzOffsetMinutes: 480,
      );
      var logs = await repo.watchMealLogs(defaults.profileId).first;
      var s = summarizeMealsForDay(logs, DateTime(2026, 12, 29));
      expect(s.meals.length, equals(1));
      expect(s.hasCalories, isFalse);

      await repo.recordMeal(
        profileId: defaults.profileId,
        mealType: MealType.lunch,
        summary: '鸡胸肉沙拉',
        caloriesKcal: 520,
        recordedAt: day,
        tzOffsetMinutes: 480,
      );
      logs = await repo.watchMealLogs(defaults.profileId).first;
      s = summarizeMealsForDay(logs, DateTime(2026, 12, 29));
      expect(s.meals.length, equals(2));
      expect(s.hasCalories, isTrue);
      expect(s.totalCalories, equals(520));
    } finally {
      await db.close();
    }
  });
}
