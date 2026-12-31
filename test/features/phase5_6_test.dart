import 'dart:io';

import 'package:drift/native.dart';
import 'package:pulse_log/core/calendar_days.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/features/integrations/wearable_connector.dart';
import 'package:pulse_log/features/medical_records/follow_ups/follow_up_repository.dart';
import 'package:pulse_log/features/medical_records/medications/medication_repository.dart';
import 'package:pulse_log/features/medical_records/visits/medical_visit_repository.dart';
import 'package:pulse_log/features/medical_records/visits/visit_models.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_workout_models.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_workout_repository.dart';
import 'package:pulse_log/seed/demo_data_loader.dart';

void main() {
  test('七天图按自然日合计，跨年不漏记，不混入未来值，缺失与零分开', () {
    final totals = dailyTotals(
      DateTime(2027, 1, 2),
      [
        (DateTime(2026, 12, 26, 23), 500),
        (DateTime(2026, 12, 27), 0),
        (DateTime(2026, 12, 31, 21), 100),
        (DateTime(2026, 12, 31, 23), 200),
        (DateTime(2027, 1, 2, 8), 250),
        (DateTime(2027, 1, 3), 900),
      ],
      (row) => row.$1,
      (row) => row.$2,
    );
    expect(totals, [0, null, null, null, 300, null, 250]);
  });

  test('Phase 5: 健康卡更新、当前/历史用药区分与复查状态流转', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final profileRepo = ProfileRepository(db);
      final defaults = await profileRepo.ensureDefaults();

      await profileRepo.updateHealthCard(
        profileId: defaults.profileId,
        displayName: '张三',
        bloodType: 'O',
        defaultHeightCm: 176,
        allergiesJson: '["青霉素"]',
        chronicConditionsJson: '["轻度鼻炎"]',
        emergencyContact: '13800000000',
      );
      final profile = await profileRepo.getActiveProfile();
      expect(profile!.bloodType, equals('O'));
      expect(profile.allergiesJson, contains('青霉素'));

      final medRepo = MedicationRepository(db);
      final m1 = await medRepo.createMedication(
        profileId: defaults.profileId,
        name: '布地奈德鼻喷雾剂',
        dosage: '1 喷',
        frequency: '每日 1 次',
        startDate: DateTime.utc(2026, 12, 1),
      );
      await medRepo.createMedication(
        profileId: defaults.profileId,
        name: '阿莫西林',
        startDate: DateTime.utc(2026, 11, 1),
        status: MedicationStatus.completed,
      );
      await medRepo.updateStatus(m1, MedicationStatus.completed);
      final meds = await medRepo.watchAll(defaults.profileId).first;
      expect(meds.length, equals(2));
      expect(
        meds.every((m) => m.status == MedicationStatus.completed.code),
        isTrue,
      );

      final followRepo = FollowUpRepository(db);
      final f1 = await followRepo.createFollowUp(
        profileId: defaults.profileId,
        dueDate: DateTime.utc(2027, 1, 10),
        content: '耳鼻喉科复查',
      );
      await followRepo.updateStatus(f1, FollowUpStatus.done);
      final fus = await followRepo.watchAll(defaults.profileId).first;
      expect(fus.single.reminderStatus, equals(FollowUpStatus.done.code));
    } finally {
      await db.close();
    }
  });

  test('Phase 6: 跨时区睡眠按醒来地归日，主睡眠均值排除午睡', () async {
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final defaults = await ProfileRepository(db).ensureDefaults();
      final repo = SleepWorkoutRepository(db);

      // 模拟跨时区航班：2026-12-20 06:00 UTC 起算 -> 14:00 UTC 醒来
      // 醒来地在 UTC-5 (offset -300)：当地时间是 2026-12-20 09:00（而非 UTC+8 的 22:00）
      await repo.recordSleep(
        profileId: defaults.profileId,
        sourceId: defaults.manualSourceId,
        startAt: DateTime.utc(2026, 12, 20, 6, 0),
        endAt: DateTime.utc(2026, 12, 20, 14, 0),
        startTzOffsetMinutes: 480,
        endTzOffsetMinutes: -300,
        sleepType: SleepType.main,
      );
      // 午睡 30 分钟不应计入主睡眠均值
      await repo.recordSleep(
        profileId: defaults.profileId,
        sourceId: defaults.manualSourceId,
        startAt: DateTime.utc(2026, 12, 20, 18, 0),
        endAt: DateTime.utc(2026, 12, 20, 18, 30),
        startTzOffsetMinutes: -300,
        endTzOffsetMinutes: -300,
        sleepType: SleepType.nap,
      );

      final all = await repo.watchSleep(defaults.profileId).first;
      final main = all.firstWhere((s) => s.sleepType == SleepType.main.code);
      expect(sleepWakeLocalDate(main), equals(DateTime(2026, 12, 20)));

      final avg = averageMainSleepMinutes(
        all,
        nowLocal: DateTime(2026, 12, 21),
      );
      expect(avg, equals(480)); // 8 小时，未混入午睡 30 分钟

      await repo.recordWorkout(
        profileId: defaults.profileId,
        sourceId: defaults.manualSourceId,
        activityType: WorkoutActivityType.running,
        startAt: DateTime.utc(2026, 12, 20, 10, 0),
        tzOffsetMinutes: 480,
        durationSeconds: 1800,
        distanceMeters: 5000,
        caloriesKcal: 320,
      );
      final workouts = await repo.watchWorkouts(defaults.profileId).first;
      final summary = summarizeWorkouts(
        workouts,
        nowLocal: DateTime(2026, 12, 21),
      );
      expect(summary.count, equals(1));
      expect(summary.totalMinutes, equals(30));
      expect(summary.totalDistanceMeters, equals(5000));
      expect(workoutMinutesByDay(workouts, DateTime(2026, 12, 21)), [
        0,
        0,
        0,
        0,
        0,
        30,
        0,
      ]);
      final before = DateTime(2026, 12, 19);
      expect(summarizeWorkouts(workouts, nowLocal: before).count, 0);
      expect(averageMainSleepMinutes(all, nowLocal: before), isNull);
    } finally {
      await db.close();
    }
  });

  test('Phase 6: 预留穿戴注册表完整，且示例数据与真实数据严格隔离', () async {
    expect(ConnectorRegistry.reservedSlots, isNotEmpty);

    final tempDir = await Directory.systemTemp.createTemp('pulselog_demo_');
    final db = AppDatabase(NativeDatabase.memory());
    try {
      final vault = AttachmentVault(Directory(p.join(tempDir.path, 'vault')));
      final defaults = await ProfileRepository(db).ensureDefaults();

      // 写入真实病历与真实体征
      final visitsRepo = MedicalVisitRepository(db, vault);
      final vitalsRepo = VitalsRepository(db);
      await visitsRepo.createVisit(
        profileId: defaults.profileId,
        draft: VisitDraft(
          visitDate: DateTime.utc(2026, 12, 1),
          tzOffsetMinutes: 480,
          hospital: '真实就诊医院',
          diagnosis: '真实记录不可被清除',
        ),
      );
      await vitalsRepo.recordVital(
        profileId: defaults.profileId,
        sourceId: defaults.manualSourceId,
        metricType: 'weight',
        value: 66.6,
        unit: 'kg',
        recordedAt: DateTime.utc(2026, 12, 2),
        tzOffsetMinutes: 480,
      );

      final loader = DemoDataLoader(db, vault);
      await loader.loadDemoData(defaults.profileId);

      // 加载后包含真实 + 示例
      expect(
        (await visitsRepo.watchVisits(profileId: defaults.profileId).first)
            .length,
        greaterThan(1),
      );
      expect(
        (await vitalsRepo.watchAllVitals(defaults.profileId).first).length,
        greaterThan(1),
      );

      // 清除后仅保留真实记录
      await loader.clearDemoData(defaults.profileId);
      final remainingVisits = await visitsRepo
          .watchVisits(profileId: defaults.profileId)
          .first;
      expect(remainingVisits.length, equals(1));
      expect(remainingVisits.single.visit.hospital, equals('真实就诊医院'));

      final remainingVitals = await vitalsRepo
          .watchAllVitals(defaults.profileId)
          .first;
      expect(remainingVitals.length, equals(1));
      expect(remainingVitals.single.valueNum, equals(66.6));
    } finally {
      await db.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    }
  });
}
