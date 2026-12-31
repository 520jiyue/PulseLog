import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';

void main() {
  late AppDatabase db;
  late ProfileRepository profiles;
  var fakeNow = 1767000000000;

  setUp(() {
    fakeNow = 1767000000000;
    db = AppDatabase(NativeDatabase.memory(), clockNowMs: () => fakeNow);
    profiles = ProfileRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('初始化时自动写入内置指标定义字典', () async {
    final metrics = await db.select(db.metricDefinitions).get();
    final codes = metrics.map((m) => m.code).toSet();
    expect(
      codes,
      containsAll([
        'height',
        'weight',
        'bmi',
        'systolic_bp',
        'diastolic_bp',
        'resting_hr',
        'spo2',
        'temperature',
        'blood_glucose',
      ]),
    );
  });

  test('ensureDefaults 幂等创建单档案、手动来源并写入 outbox', () async {
    final first = await profiles.ensureDefaults(displayName: '测试档案');
    final second = await profiles.ensureDefaults(displayName: '不应覆盖');

    expect(second.profileId, equals(first.profileId));
    expect(second.manualSourceId, equals(first.manualSourceId));

    final profile = await profiles.getActiveProfile();
    expect(profile, isNotNull);
    expect(profile!.displayName, equals('测试档案'));

    final outbox = await db.listPendingOutbox();
    expect(outbox.map((e) => e.entityTable).toList(), [
      'user_profiles',
      'data_sources',
    ]);
  });

  test('外键约束开启并阻止孤儿病历记录', () async {
    expect(
      () => db.into(db.medicalVisits).insert(
            MedicalVisitsCompanion.insert(
              id: 'visit-orphan',
              profileId: 'missing-profile',
              visitDate: fakeNow,
              tzOffsetMinutes: 480,
              hospital: '测试医院',
              createdAt: fakeNow,
              updatedAt: fakeNow,
              deviceId: 'dev-1',
            ),
          ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('允许同刻多条手录体征，但外部 source_id+metric_type+external_id 唯一', () async {
    final ids = await profiles.ensureDefaults();
    final deviceId = await db.getOrCreateDeviceId();

    // 两条无 externalId 的手录记录在同一时刻共存
    for (var i = 0; i < 2; i++) {
      await db.into(db.vitalRecords).insert(
            VitalRecordsCompanion.insert(
              id: 'manual-$i',
              profileId: ids.profileId,
              sourceId: ids.manualSourceId,
              metricType: 'weight',
              valueNum: 65.0 + i * 0.2,
              unit: 'kg',
              recordedAt: fakeNow,
              tzOffsetMinutes: 480,
              createdAt: fakeNow,
              updatedAt: fakeNow,
              deviceId: deviceId,
            ),
          );
    }

    // 外部导入来源 ID + metricType + externalId 唯一约束
    final extSourceId = 'src-hc';
    await db.into(db.dataSources).insert(
          DataSourcesCompanion.insert(
            id: extSourceId,
            profileId: ids.profileId,
            providerKey: 'health_connect',
            displayName: 'Health Connect',
            createdAt: fakeNow,
            updatedAt: fakeNow,
            deviceId: deviceId,
          ),
        );

    await db.into(db.vitalRecords).insert(
          VitalRecordsCompanion.insert(
            id: 'ext-1',
            profileId: ids.profileId,
            sourceId: extSourceId,
            metricType: 'resting_hr',
            valueNum: 62,
            unit: 'bpm',
            recordedAt: fakeNow,
            tzOffsetMinutes: 480,
            externalId: const Value('hc-row-001'),
            createdAt: fakeNow,
            updatedAt: fakeNow,
            deviceId: deviceId,
          ),
        );

    expect(
      () => db.into(db.vitalRecords).insert(
            VitalRecordsCompanion.insert(
              id: 'ext-dup',
              profileId: ids.profileId,
              sourceId: extSourceId,
              metricType: 'resting_hr',
              valueNum: 63,
              unit: 'bpm',
              recordedAt: fakeNow,
              tzOffsetMinutes: 480,
              externalId: const Value('hc-row-001'),
              createdAt: fakeNow,
              updatedAt: fakeNow,
              deviceId: deviceId,
            ),
          ),
      throwsA(isA<SqliteException>()),
    );

    final rows = await db.select(db.vitalRecords).get();
    expect(rows.length, equals(3));
  });

  test('SourceSyncStates 更新不影响 data_sources 与 sync_outbox', () async {
    final ids = await profiles.ensureDefaults();
    final beforeOutbox = (await db.listPendingOutbox()).length;

    await db.into(db.sourceSyncStates).insert(
          SourceSyncStatesCompanion.insert(
            sourceId: ids.manualSourceId,
            recordType: 'vitals',
            lastSyncCursor: const Value('cursor-1'),
            lastSyncAt: Value(fakeNow),
            status: const Value('idle'),
          ),
        );

    final afterOutbox = (await db.listPendingOutbox()).length;
    expect(afterOutbox, equals(beforeOutbox));

    final state = await (db.select(db.sourceSyncStates)
          ..where((t) => t.sourceId.equals(ids.manualSourceId)))
        .getSingle();
    expect(state.lastSyncCursor, equals('cursor-1'));
  });

  test('resetLocalSyncIdentityAfterRestore 清空队列和游标并重建 deviceId', () async {
    final ids = await profiles.ensureDefaults();
    final oldDeviceId = await db.getOrCreateDeviceId();

    await db.into(db.sourceSyncStates).insert(
          SourceSyncStatesCompanion.insert(
            sourceId: ids.manualSourceId,
            recordType: 'sleep',
            lastSyncCursor: const Value('cursor-sleep'),
          ),
        );
    expect(await db.listPendingOutbox(), isNotEmpty);

    await db.resetLocalSyncIdentityAfterRestore();

    final newDeviceId = await db.getOrCreateDeviceId();
    expect(newDeviceId, isNot(equals(oldDeviceId)));
    expect(await db.listPendingOutbox(), isEmpty);
    expect(await db.select(db.sourceSyncStates).get(), isEmpty);
  });
}
