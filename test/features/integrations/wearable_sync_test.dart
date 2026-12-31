import 'package:drift/native.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_metrics.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_workout_repository.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_mi_fitness_connector.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/features/integrations/health_file_importer.dart';
import 'package:pulse_log/features/integrations/wearable_connector.dart';
import 'package:pulse_log/features/integrations/wearable_sync_service.dart';

class _Pages implements WearableConnector {
  final starts = <String?>[];
  bool interrupt = true;
  @override
  String get providerKey => 'xiaomi_mi_fitness';
  @override
  String get displayName => '测试设备';
  @override
  ConnectorKind get kind => ConnectorKind.platformApi;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<bool> requestAuthorization() async => true;
  @override
  Future<SyncBatch> fetchSince({String? cursor, DateTime? startTime, DateTime? endTime}) async {
    starts.add(cursor);
    final n = int.parse(cursor ?? '0');
    if (n == 6 && interrupt) throw StateError('模拟中断');
    return SyncBatch(
      hasMore: n < 7,
      nextCursor: '${n + 1}',
      workouts: [
        WorkoutDraft(
          activityType: 'running',
          startAt: DateTime.utc(2026, 3, n + 1),
          tzOffsetMinutes: 480,
          durationSeconds: 1200,
          externalId: 'workout$n',
        ),
      ],
    );
  }
}

void main() {
  test('空列表与云端出错、缺失列表分开处理', () {
    final check = XiaomiMiFitnessConnector.checkedRows;
    for (final response in <Map<String, dynamic>>[
      {
        'code': 1,
        'result': {'data_list': []},
      },
      {'code': 0, 'result': {}},
      {
        'code': 0,
        'result': {
          'data_list': [false],
        },
      },
    ]) {
      expect(() => check(response, 'data_list'), throwsStateError);
    }
    expect(
      check({
        'code': 0,
        'result': {'data_list': []},
      }, 'data_list'),
      isEmpty,
    );
  });
  test('小米成功同步后隐藏示例睡眠，手动和云端记录保留，摘要随原记录更新', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final defaults = await ProfileRepository(db).ensureDefaults();
    final profile = defaults.profileId;
    final service = WearableSyncService(db);
    final repo = SleepWorkoutRepository(db);
    final demo = await service.ensureDataSource(
      profileId: profile,
      providerKey: 'demo_seed',
      displayName: '示例',
    );
    final start = DateTime.utc(2026, 12, 29, 15);
    for (final source in [demo, defaults.manualSourceId]) {
      await repo.recordSleep(
        profileId: profile,
        sourceId: source,
        startAt: start,
        endAt: start.add(const Duration(hours: 7)),
        startTzOffsetMinutes: 480,
        endTzOffsetMinutes: 480,
      );
    }
    expect(await repo.watchSleep(profile).first, hasLength(2));
    final connector = _Pages()..interrupt = false;
    final run = await service.syncConnector(
      profileId: profile,
      connector: connector,
      accountScope: 'scopeA',
    );
    expect((await repo.watchSleep(profile).first).single.sourceId, defaults.manualSourceId);
    Future<SyncResult> send(int avg) => service.ingestBatch(
      profileId: profile,
      sourceId: run.sourceId,
      providerKey: connector.providerKey,
      batch: SyncBatch(
        sleepSessions: XiaomiMiFitnessConnector.parseSleepResponse({
          'result': {
            'data_list': [
              {
                'time': start.millisecondsSinceEpoch ~/ 1000,
                'value': {
                  'avg_hr': avg,
                  'avg_spo2': 97,
                  'min_spo2': 0,
                  'awake_count': 0,
                  'other': 'private',
                  'duration': 410,
                },
              },
            ],
          },
        }),
      ),
    );
    expect((await send(66)).sleepInserted, 1);
    expect((await send(66)).sleepSkipped, 1);
    expect((await send(68)).updated, 1);
    final rows = await repo.watchSleep(profile).first;
    expect(rows, hasLength(2));
    final data = SleepMetrics.decode(
      rows.singleWhere((s) => s.sourceId == run.sourceId).stagesJson,
    );
    expect(data, {'avg_hr': 68, 'avg_spo2': 97, 'awake_count': 0});
    expect(await db.select(db.sleepSessions).get(), hasLength(3));
  });

  test('跨六批中断后继续，切换账号不沿用游标或合并同一外部 ID', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final pid = (await ProfileRepository(db).ensureDefaults()).profileId;
    final svc = WearableSyncService(db);
    final pages = _Pages();
    Future<SyncResult> run(String account) =>
        svc.syncConnector(profileId: pid, connector: pages, accountScope: account);
    await expectLater(run('A'), throwsStateError);
    final partial = await db.select(db.sourceSyncStates).getSingle();
    expect(partial.status, 'partial');
    expect(partial.lastSyncCursor, '6');
    pages.interrupt = false;
    pages.starts.clear();
    final result = await run('A');
    expect(pages.starts, ['6', '7']);
    expect(result.totalInserted, 2);
    expect(result.partial, false);
    pages.starts.clear();
    final other = await run('B');
    expect(pages.starts.first, isNull);
    expect(other.totalInserted, 8);
    expect(other.sourceId, isNot(result.sourceId));
    final overlap = await svc.ingestBatch(
      profileId: pid,
      sourceId: result.sourceId,
      providerKey: pages.providerKey,
      batch: SyncBatch(
        workouts: [
          WorkoutDraft(
            activityType: 'running',
            startAt: DateTime.utc(2026, 3, 1, 0, 1),
            tzOffsetMinutes: 480,
            durationSeconds: 1210,
            externalId: 'changed',
          ),
        ],
      ),
    );
    expect(overlap.needsReview, 1);
    expect((await db.select(db.workoutRecords).get()).length, 17);
  });
  test('WearableSyncService 幂等去重并处理 deletedExternalIds 软删除', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final defaults = await ProfileRepository(db).ensureDefaults();
    final svc = WearableSyncService(db);
    final sourceId = await svc.ensureDataSource(
      profileId: defaults.profileId,
      providerKey: 'health_connect',
      displayName: 'Health Connect',
    );

    final t0 = DateTime.utc(2026, 12, 28, 16, 0);
    final batch = SyncBatch(
      vitals: [
        VitalDraft(
          metricType: 'resting_hr',
          value: 58,
          unit: 'bpm',
          recordedAt: t0,
          tzOffsetMinutes: 480,
          externalId: 'hc_hr_1',
        ),
      ],
      sleepSessions: [
        SleepDraft(
          startAt: t0,
          endAt: t0.add(const Duration(hours: 7)),
          startTzOffsetMinutes: 480,
          endTzOffsetMinutes: 540,
          deepMinutes: 90,
          lightMinutes: 250,
          remMinutes: 60,
          awakeMinutes: 20,
          externalId: 'hc_sleep_1',
        ),
      ],
      workouts: [
        WorkoutDraft(
          activityType: 'running',
          startAt: t0.add(const Duration(hours: 9)),
          tzOffsetMinutes: 480,
          durationSeconds: 1800,
          distanceMeters: 5000,
          externalId: 'hc_run_1',
        ),
      ],
    );

    final first = await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'health_connect',
      batch: batch,
    );
    expect(first.totalInserted, 3);
    expect(first.totalSkipped, 0);

    // 重复导入同一批，必须全部去重跳过
    final second = await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'health_connect',
      batch: batch,
    );
    expect(second.totalInserted, 0);
    expect(second.totalSkipped, 3);

    // 删除外部 ID
    final del = await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'health_connect',
      batch: const SyncBatch(deletedExternalIds: ['hc_hr_1']),
    );
    expect(del.deletedCount, 1);
    await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'health_connect',
      batch: batch,
    );
    expect((await db.select(db.vitalRecords).get()).length, 1);
  });

  test('小米删除后重拉、修订和重复拉取', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final defaults = await ProfileRepository(db).ensureDefaults();
    final svc = WearableSyncService(db);
    final sourceId = await svc.ensureDataSource(
      profileId: defaults.profileId,
      providerKey: 'xiaomi_mi_fitness',
      displayName: 'Health Connect',
    );

    final t0 = DateTime.utc(2026, 12, 28, 16, 0);
    final batch = SyncBatch(
      vitals: [
        VitalDraft(
          metricType: 'resting_hr',
          value: 58,
          unit: 'bpm',
          recordedAt: t0,
          tzOffsetMinutes: 480,
          externalId: 'hc_hr_1',
        ),
      ],
      sleepSessions: [
        SleepDraft(
          startAt: t0,
          endAt: t0.add(const Duration(hours: 7)),
          startTzOffsetMinutes: 480,
          endTzOffsetMinutes: 540,
          deepMinutes: 90,
          lightMinutes: 250,
          remMinutes: 60,
          awakeMinutes: 20,
          externalId: 'hc_sleep_1',
        ),
      ],
      workouts: [
        WorkoutDraft(
          activityType: 'running',
          startAt: t0.add(const Duration(hours: 9)),
          tzOffsetMinutes: 480,
          durationSeconds: 1800,
          distanceMeters: 5000,
          externalId: 'hc_run_1',
        ),
      ],
    );

    final first = await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'xiaomi_mi_fitness',
      batch: batch,
    );
    expect(first.totalInserted, 3);
    expect(first.totalSkipped, 0);

    // 重复导入同一批，必须全部去重跳过
    final second = await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'xiaomi_mi_fitness',
      batch: batch,
    );
    expect(second.totalInserted, 0);
    expect(second.totalSkipped, 3);

    // 删除外部 ID
    final del = await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'xiaomi_mi_fitness',
      batch: const SyncBatch(deletedExternalIds: ['hc_hr_1']),
    );
    expect(del.deletedCount, 1);
    final original = await db.select(db.vitalRecords).getSingle();
    await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'xiaomi_mi_fitness',
      batch: batch,
    );
    final restored = await db.select(db.vitalRecords).getSingle();
    expect(restored.id, original.id);
    expect(restored.deletedAt, isNull);
    final corrected = SyncBatch(
      vitals: [
        for (final name in ['hc_hr_1', 'another'])
          VitalDraft(
            metricType: 'resting_hr',
            value: 65,
            unit: 'bpm',
            recordedAt: t0,
            tzOffsetMinutes: 480,
            externalId: name,
          ),
      ],
    );
    final res = await svc.ingestBatch(
      profileId: defaults.profileId,
      sourceId: sourceId,
      providerKey: 'xiaomi_mi_fitness',
      batch: corrected,
    );
    expect(res.updated, 1);
    expect(res.totalInserted, 1);
    expect((await db.select(db.vitalRecords).get()).map((e) => e.valueNum), [65, 65]);
  });

  test('HealthFileImporter 解析 GPX 轨迹并生成稳定 externalId', () {
    const sampleGpx = '''
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1">
  <trk>
    <name>晨跑训练</name>
    <type>running</type>
    <trkseg>
      <trkpt lat="39.9042" lon="116.4074">
        <time>2026-12-28T00:00:00Z</time>
        <extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>142</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions>
      </trkpt>
      <trkpt lat="39.9142" lon="116.4074">
        <time>2026-12-28T00:10:00Z</time>
        <extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>160</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions>
      </trkpt>
    </trkseg>
  </trk>
</gpx>
''';
    final b1 = HealthFileImporter.parseGpx(sampleGpx);
    final b2 = HealthFileImporter.parseGpx(sampleGpx);

    expect(b1.workouts.length, 1);
    final w = b1.workouts.first;
    expect(w.activityType, 'running');
    expect(w.durationSeconds, 600);
    expect(w.distanceMeters, greaterThan(1000));
    expect(w.avgHr, closeTo(151, 0.1));
    expect(w.maxHr, 160);
    expect(w.externalId, b2.workouts.first.externalId);
  });

  test('HealthFileImporter 解析中英文健康 CSV 并去重', () {
    const csv = '''
时间,指标类型,数值,单位
2026-12-28T08:00:00Z,体重,68.5,kg
2026-12-28T08:05:00Z,resting_hr,56,bpm
2026-12-28T08:10:00Z,血氧,98,%
''';
    final batch = HealthFileImporter.parseHealthCsv(csv);
    expect(batch.vitals.length, 3);
    expect(batch.vitals[0].metricType, 'weight');
    expect(batch.vitals[1].metricType, 'resting_hr');
    expect(batch.vitals[2].metricType, 'spo2');
  });
}
