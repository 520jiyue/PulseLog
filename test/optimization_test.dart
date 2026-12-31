import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/ai_config_store.dart';
import 'package:pulse_log/features/agent/services/agent_repository.dart';
import 'package:pulse_log/features/vitals/blood_pressure.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/features/daily_habits/daily_habits_repository.dart';

void main() {
  test('切换服务不继承密钥和聊天', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final d = await ProfileRepository(db).ensureDefaults();
    final store = AiConfigStore(db, InMemoryKeyStore());
    const a = AiConfig(baseUrl: 'https://a.example/v1', apiKey: 'tokenA', modelName: 'model');
    await store.save(a);
    expect((await store.load()).apiKey, 'tokenA');
    await db.customStatement(
      "UPDATE app_meta SET value='https://b.example/v1' WHERE key='ai_base_url'",
    );
    expect((await store.load()).apiKey, isEmpty);
    final repo = AgentRepository(db);
    final first = await repo.getOrCreateDefaultConversation(d.profileId, service: 'aaa');
    final other = await repo.getOrCreateDefaultConversation(d.profileId, service: 'bbb');
    expect(first.id, isNot(other.id));
  });
  test('体温别名与不同组血压', () async {
    final a = AgentDraftAction.fromJson({
      'kind': 'vital',
      'metric_type': 'body_temp',
      'value': 36.6,
    }) as VitalDraftAction;
    expect(a.metricType, 'temperature');
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final d = await ProfileRepository(db).ensureDefaults();
    final repo = VitalsRepository(db);
    await repo.recordBloodPressure(
      profileId: d.profileId,
      sourceId: d.manualSourceId,
      systolic: 120,
      diastolic: 80,
      recordedAt: DateTime.utc(2026),
      tzOffsetMinutes: 0,
    );
    await repo.recordVital(
      profileId: d.profileId,
      sourceId: d.manualSourceId,
      metricType: 'systolic_bp',
      value: 130,
      unit: 'mmHg',
      recordedAt: DateTime.utc(2026, 1, 2),
      tzOffsetMinutes: 0,
    );
    final rows = await repo.watchAllVitals(d.profileId).first;
    expect(groupBloodPressures(rows).single.systolic, 120);
    expect(groupBloodPressures(rows.take(1).toList()), isEmpty);
  });
  for (final days in [0, 7, 365]) {
    test('固定样本：$days 天饮水、餐食和睡眠', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final d = await ProfileRepository(db).ensureDefaults();
      final today = DateTime(2026, 12, 30, 8);
      await db.batch((batch) {
        for (var i = 0; i < days; i++) {
          final date = today.subtract(Duration(days: i));
          final t = date.millisecondsSinceEpoch;
          final offset = date.timeZoneOffset.inMinutes;
          for (var j = 0; j < 8; j++) {
            batch.insert(
              db.waterLogs,
              WaterLogsCompanion.insert(
                id: 'w$i-$j',
                profileId: d.profileId,
                amountMl: 200,
                recordedAt: t + j * 3600000,
                tzOffsetMinutes: offset,
                createdAt: t,
                updatedAt: t,
                deviceId: 'fixture',
              ),
            );
          }
          for (var j = 0; j < 3; j++) {
            batch.insert(
              db.mealLogs,
              MealLogsCompanion.insert(
                id: 'm$i-$j',
                profileId: d.profileId,
                mealType: ['breakfast', 'lunch', 'dinner'][j],
                summary: '样本',
                recordedAt: t + j * 18000000,
                tzOffsetMinutes: offset,
                createdAt: t,
                updatedAt: t,
                deviceId: 'fixture',
              ),
            );
          }
          batch.insert(
            db.sleepSessions,
            SleepSessionsCompanion.insert(
              id: 's$i',
              profileId: d.profileId,
              sourceId: d.manualSourceId,
              startAt: t - 28800000,
              endAt: t,
              tzOffsetMinutes: offset,
              endOffsetMinutes: offset,
              totalMinutes: 480,
              createdAt: t,
              updatedAt: t,
              deviceId: 'fixture',
            ),
          );
        }
      });
      final habits = DailyHabitsRepository(db);
      for (final range in [false, true]) {
        final samples = <int>[];
        for (var i = 0; i < 11; i++) {
          final timer = Stopwatch()..start();
          final water = await habits.watchWaterLogs(d.profileId, day: range ? today : null).first;
          final meals = await habits.watchMealLogs(d.profileId, day: range ? today : null).first;
          expect(water.length, range ? (days == 0 ? 0 : 8) : days * 8);
          expect(meals.length, range ? (days == 0 ? 0 : 3) : days * 3);
          expect(sumWaterForDay(water, today), days == 0 ? 0 : 1600);
          expect(summarizeMealsForDay(meals, today).meals.length, days == 0 ? 0 : 3);
          if (i > 0) samples.add(timer.elapsedMicroseconds);
        }
        samples.sort();
        final median = (samples[4] + samples[5]) ~/ 2;
        // ignore: avoid_print
        print('day-query days=$days range=$range median-us=$median');
      }
      expect((await db.select(db.waterLogs).get()).length, days * 8);
      expect((await db.select(db.mealLogs).get()).length, days * 3);
      expect((await db.select(db.sleepSessions).get()).length, days);
    });
  }
}
