import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../core/database/app_database.dart';
import '../features/daily_habits/daily_habits_repository.dart';
import '../features/medical_records/follow_ups/follow_up_repository.dart';
import '../features/medical_records/lab_reports/lab_report_repository.dart';
import '../features/medical_records/medications/medication_repository.dart';
import '../features/medical_records/visits/medical_visit_repository.dart';
import '../features/medical_records/visits/visit_models.dart';
import '../features/vitals/vitals_repository.dart';
import '../features/workouts_sleep/sleep_workout_models.dart';
import '../features/workouts_sleep/sleep_workout_repository.dart';
import '../core/vault/attachment_vault.dart';

/// 隔离示例数据加载器（仅用于演示与体验，所有数据带有 `demo_seed` 来源或 `示例` 标签，
/// 清理时严格按来源与标签隔离，绝不误删真实健康记录）。
class DemoDataLoader {
  DemoDataLoader(this._db, this._vault);

  static const demoProviderKey = 'demo_seed';
  static const demoTag = '示例数据';
  static const _uuid = Uuid();

  final AppDatabase _db;
  final AttachmentVault _vault;

  Future<String> _ensureDemoSource(String profileId) async {
    final existing = await (_db.select(_db.dataSources)
          ..where(
            (t) =>
                t.profileId.equals(profileId) &
                t.providerKey.equals(demoProviderKey) &
                t.deletedAt.isNull(),
          ))
        .getSingleOrNull();
    if (existing != null) return existing.id;

    final id = _uuid.v4();
    final now = _db.nowMs();
    final deviceId = await _db.getOrCreateDeviceId();
    await _db.into(_db.dataSources).insert(
          DataSourcesCompanion.insert(
            id: id,
            profileId: profileId,
            providerKey: demoProviderKey,
            displayName: '示例演示数据',
            priority: const Value(10),
            createdAt: now,
            updatedAt: now,
            deviceId: deviceId,
          ),
        );
    return id;
  }

  Future<void> loadDemoData(String profileId) async {
    final demoSourceId = await _ensureDemoSource(profileId);
    final now = DateTime.now();
    final tz = now.timeZoneOffset.inMinutes;

    final visitsRepo = MedicalVisitRepository(_db, _vault);
    final vitalsRepo = VitalsRepository(_db);
    final labRepo = LabReportRepository(_db);
    final medRepo = MedicationRepository(_db);
    final followUpRepo = FollowUpRepository(_db);
    final swRepo = SleepWorkoutRepository(_db);
    final habitsRepo = DailyHabitsRepository(_db);

    // 今日喝水与饮食示例
    final existingWater = await (_db.select(_db.waterLogs)
          ..where((t) => t.profileId.equals(profileId) & t.note.equals(demoTag)))
        .get();
    if (existingWater.isEmpty) {
      await habitsRepo.recordWater(
        profileId: profileId,
        amountMl: 300,
        drinkType: DrinkType.water,
        recordedAt: DateTime(now.year, now.month, now.day, 8, 15).toUtc(),
        tzOffsetMinutes: tz,
        note: demoTag,
      );
      await habitsRepo.recordWater(
        profileId: profileId,
        amountMl: 250,
        drinkType: DrinkType.coffee,
        recordedAt: DateTime(now.year, now.month, now.day, 10, 0).toUtc(),
        tzOffsetMinutes: tz,
        note: demoTag,
      );
      await habitsRepo.recordWater(
        profileId: profileId,
        amountMl: 400,
        drinkType: DrinkType.water,
        recordedAt: DateTime(now.year, now.month, now.day, 14, 0).toUtc(),
        tzOffsetMinutes: tz,
        note: demoTag,
      );
    }

    final existingMeals = await (_db.select(_db.mealLogs)
          ..where((t) => t.profileId.equals(profileId) & t.note.equals(demoTag)))
        .get();
    if (existingMeals.isEmpty) {
      await habitsRepo.recordMeal(
        profileId: profileId,
        mealType: MealType.breakfast,
        summary: '全麦吐司 + 水煮蛋 + 无糖豆浆',
        caloriesKcal: 360,
        recordedAt: DateTime(now.year, now.month, now.day, 8, 0).toUtc(),
        tzOffsetMinutes: tz,
        note: demoTag,
      );
      await habitsRepo.recordMeal(
        profileId: profileId,
        mealType: MealType.lunch,
        summary: '鸡胸肉沙拉 + 糙米饭',
        caloriesKcal: 540,
        recordedAt: DateTime(now.year, now.month, now.day, 12, 30).toUtc(),
        tzOffsetMinutes: tz,
        note: demoTag,
      );
    }

    // 病历示例（仅在未插入过 demoTag 时写入）
    final existingVisits = await (_db.select(_db.medicalVisits)
          ..where(
            (t) =>
                t.profileId.equals(profileId) &
                t.tagsJson.like('%$demoTag%') &
                t.deletedAt.isNull(),
          ))
        .get();
    if (existingVisits.isEmpty) {
      final v1 = await visitsRepo.createVisit(
        profileId: profileId,
        draft: VisitDraft(
          visitDate: now.subtract(const Duration(days: 12)).toUtc(),
          tzOffsetMinutes: tz,
          hospital: '协和医院（示例）',
          department: '呼吸内科',
          doctorName: '林医生',
          visitType: VisitType.outpatient,
          chiefComplaint: '持续干咳 4 天，夜间加重',
          diagnosis: '急性上呼吸道感染，建议多饮水与对症治疗',
          notes: '若 1 周后仍有发热或咳痰，需复查血常规',
          tags: const [demoTag, '呼吸'],
        ),
      );
      await visitsRepo.createVisit(
        profileId: profileId,
        draft: VisitDraft(
          visitDate: now.subtract(const Duration(days: 45)).toUtc(),
          tzOffsetMinutes: tz,
          hospital: '第一人民医院（示例）',
          department: '体检中心',
          visitType: VisitType.checkup,
          diagnosis: '年度常规体检，血压及空腹血糖均在正常范围，建议增加有氧运动',
          tags: const [demoTag, '体检'],
        ),
      );

      await medRepo.createMedication(
        profileId: profileId,
        visitId: v1,
        name: '复方福尔可定口服溶液',
        dosage: '10 mL',
        frequency: '每日 3 次',
        startDate: now.subtract(const Duration(days: 12)).toUtc(),
        status: MedicationStatus.active,
        note: demoTag,
      );
      await medRepo.createMedication(
        profileId: profileId,
        name: '维生素 D3 滴剂',
        dosage: '800 IU',
        frequency: '每日 1 次',
        startDate: now.subtract(const Duration(days: 60)).toUtc(),
        endDate: now.subtract(const Duration(days: 15)).toUtc(),
        status: MedicationStatus.completed,
        note: demoTag,
      );
      await followUpRepo.createFollowUp(
        profileId: profileId,
        visitId: v1,
        dueDate: now.add(const Duration(days: 14)).toUtc(),
        content: '[$demoTag] 呼吸科复查症状与体温趋势',
      );
      await labRepo.createReport(
        profileId: profileId,
        visitId: v1,
        hospital: '协和医院（示例）',
        title: '血常规（$demoTag）',
        reportDate: now.subtract(const Duration(days: 12)).toUtc(),
        tzOffsetMinutes: tz,
        results: const [
          LabResultDraft(
            itemCode: 'WBC',
            itemNameRaw: '白细胞计数',
            valueNum: 10.4,
            unit: '10^9/L',
            refLow: 3.5,
            refHigh: 9.5,
            abnormalFlag: AbnormalFlag.high,
          ),
          LabResultDraft(
            itemCode: 'HGB',
            itemNameRaw: '血红蛋白',
            valueNum: 142,
            unit: 'g/L',
            refLow: 130,
            refHigh: 175,
            abnormalFlag: AbnormalFlag.normal,
          ),
        ],
      );
    }

    // 身高/体重/血压示例（使用 externalId 保证幂等）
    final hExt = await (_db.select(_db.vitalRecords)
          ..where((t) => t.sourceId.equals(demoSourceId) & t.externalId.equals('demo_height_1')))
        .getSingleOrNull();
    if (hExt == null) {
      await vitalsRepo.recordVital(
        profileId: profileId,
        sourceId: demoSourceId,
        metricType: 'height',
        value: 175,
        unit: 'cm',
        recordedAt: now.subtract(const Duration(days: 35)).toUtc(),
        tzOffsetMinutes: tz,
        externalId: 'demo_height_1',
        note: demoTag,
      );
      const weights = [70.4, 70.1, 69.8, 69.5, 69.2, 69.0];
      for (var i = 0; i < weights.length; i++) {
        await vitalsRepo.recordVital(
          profileId: profileId,
          sourceId: demoSourceId,
          metricType: 'weight',
          value: weights[i],
          unit: 'kg',
          recordedAt: now.subtract(Duration(days: (weights.length - i) * 5)).toUtc(),
          tzOffsetMinutes: tz,
          externalId: 'demo_weight_$i',
          note: demoTag,
        );
      }
      await vitalsRepo.recordBloodPressure(
        profileId: profileId,
        sourceId: demoSourceId,
        systolic: 118,
        diastolic: 76,
        recordedAt: now.subtract(const Duration(days: 2)).toUtc(),
        tzOffsetMinutes: tz,
        note: demoTag,
      );
    }

    // 7 天睡眠与 3 次运动示例
    final existingSleep = await (_db.select(_db.sleepSessions)
          ..where((t) => t.sourceId.equals(demoSourceId) & t.deletedAt.isNull()))
        .get();
    if (existingSleep.isEmpty) {
      for (var d = 0; d < 7; d++) {
        final wake = DateTime(now.year, now.month, now.day - d, 7, 10);
        final durationMin = 410 + (d % 3) * 25;
        final sleepStart = wake.subtract(Duration(minutes: durationMin));
        await swRepo.recordSleep(
          profileId: profileId,
          sourceId: demoSourceId,
          startAt: sleepStart.toUtc(),
          endAt: wake.toUtc(),
          startTzOffsetMinutes: tz,
          endTzOffsetMinutes: tz,
          sleepType: SleepType.main,
          deepMinutes: 95 + (d % 2) * 15,
          lightMinutes: durationMin - 190 - (d % 2) * 15,
          remMinutes: 80,
          awakeMinutes: 15,
          sleepScore: 80 + (d % 3) * 4,
          externalId: 'demo_sleep_$d',
        );
      }
      final napWake = DateTime(now.year, now.month, now.day - 1, 13, 35);
      await swRepo.recordSleep(
        profileId: profileId,
        sourceId: demoSourceId,
        startAt: napWake.subtract(const Duration(minutes: 25)).toUtc(),
        endAt: napWake.toUtc(),
        startTzOffsetMinutes: tz,
        endTzOffsetMinutes: tz,
        sleepType: SleepType.nap,
        externalId: 'demo_nap_1',
      );
    }

    final existingWorkouts = await (_db.select(_db.workoutRecords)
          ..where((t) => t.sourceId.equals(demoSourceId) & t.deletedAt.isNull()))
        .get();
    if (existingWorkouts.isEmpty) {
      await swRepo.recordWorkout(
        profileId: profileId,
        sourceId: demoSourceId,
        activityType: WorkoutActivityType.running,
        startAt: now.subtract(const Duration(days: 1, hours: 10)).toUtc(),
        tzOffsetMinutes: tz,
        durationSeconds: 1860,
        distanceMeters: 5200,
        caloriesKcal: 340,
        avgHr: 148,
        note: demoTag,
        externalId: 'demo_workout_1',
      );
      await swRepo.recordWorkout(
        profileId: profileId,
        sourceId: demoSourceId,
        activityType: WorkoutActivityType.strength,
        startAt: now.subtract(const Duration(days: 3, hours: 8)).toUtc(),
        tzOffsetMinutes: tz,
        durationSeconds: 2700,
        caloriesKcal: 260,
        avgHr: 118,
        note: demoTag,
        externalId: 'demo_workout_2',
      );
      await swRepo.recordWorkout(
        profileId: profileId,
        sourceId: demoSourceId,
        activityType: WorkoutActivityType.cycling,
        startAt: now.subtract(const Duration(days: 5, hours: 6)).toUtc(),
        tzOffsetMinutes: tz,
        durationSeconds: 3000,
        distanceMeters: 14500,
        caloriesKcal: 410,
        avgHr: 132,
        note: demoTag,
        externalId: 'demo_workout_3',
      );
    }
  }

  /// 仅清理示例演示数据，保留全部真实用户记录。
  Future<void> clearDemoData(String profileId) async {
    await _db.transaction(() async {
      final demoSource = await (_db.select(_db.dataSources)
            ..where(
              (t) =>
                  t.profileId.equals(profileId) &
                  t.providerKey.equals(demoProviderKey),
            ))
          .getSingleOrNull();
      if (demoSource != null) {
        await (_db.delete(_db.vitalRecords)
              ..where((t) => t.sourceId.equals(demoSource.id)))
            .go();
        await (_db.delete(_db.sleepSessions)
              ..where((t) => t.sourceId.equals(demoSource.id)))
            .go();
        await (_db.delete(_db.workoutRecords)
              ..where((t) => t.sourceId.equals(demoSource.id)))
            .go();
      }
      final demoReports = await (_db.select(_db.labReports)
            ..where(
              (t) =>
                  t.profileId.equals(profileId) & t.title.like('%$demoTag%'),
            ))
          .get();
      for (final r in demoReports) {
        await (_db.delete(_db.labResults)..where((t) => t.reportId.equals(r.id)))
            .go();
        await (_db.delete(_db.labReports)..where((t) => t.id.equals(r.id))).go();
      }
      await (_db.delete(_db.medications)
            ..where(
              (t) => t.profileId.equals(profileId) & t.note.equals(demoTag),
            ))
          .go();
      await (_db.delete(_db.followUps)
            ..where(
              (t) =>
                  t.profileId.equals(profileId) &
                  t.content.like('%$demoTag%'),
            ))
          .go();
      await (_db.delete(_db.medicalVisits)
            ..where(
              (t) =>
                  t.profileId.equals(profileId) &
                  t.tagsJson.like('%$demoTag%'),
            ))
          .go();
      await (_db.delete(_db.waterLogs)
            ..where(
              (t) => t.profileId.equals(profileId) & t.note.equals(demoTag),
            ))
          .go();
      await (_db.delete(_db.mealLogs)
            ..where(
              (t) => t.profileId.equals(profileId) & t.note.equals(demoTag),
            ))
          .go();
    });
  }
}
