import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/features/agent/models/agent_models.dart';
import 'package:pulse_log/features/agent/services/workout_adjustment.dart';
import 'package:pulse_log/features/integrations/wearable_sync_service.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_session_store.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_sync_controller.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_mi_fitness_connector.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_workout_models.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_workout_repository.dart';
import 'package:pulse_log/features/workouts_sleep/workout_editor.dart';

class _SyncProbe extends XiaomiSyncController {
  final calls = <(int, bool)>[];
  @override
  Future<SyncResult?> syncNow({int daysBack = 14, bool silent = false}) async {
    calls.add((daysBack, silent));
    return null;
  }
}

void main() {
  test('已连接时启动强制同步，回前台仍节流，断开不请求', () async {
    final store = XiaomiSessionStore(InMemoryKeyStore());
    final container = ProviderContainer(
      overrides: [
        xiaomiSessionStoreProvider.overrideWithValue(store),
        xiaomiSyncControllerProvider.overrideWith(_SyncProbe.new),
      ],
    );
    addTearDown(container.dispose);
    final ctrl = container.read(xiaomiSyncControllerProvider.notifier) as _SyncProbe;
    await ctrl.maybeAutoSync(coldStart: true);
    expect(ctrl.calls, isEmpty);
    await store.save(
      const XiaomiSession(
        ssecurity: 'test',
        serviceToken: 'test',
        cUserId: 'demo',
        userId: 'demo',
        deviceId: 'test',
      ),
    );
    await store.setLastAutoSyncMs(DateTime.now().millisecondsSinceEpoch);
    await ctrl.maybeAutoSync(coldStart: true);
    await ctrl.maybeAutoSync();
    expect(ctrl.calls, [(7, true)]);
    await store.setLastAutoSyncMs(0);
    await ctrl.maybeAutoSync();
    expect(ctrl.calls, [(7, true), (7, true)]);
  });
  test('运动目录兼容旧代码，区分室内、爬坡、徒步、球类和力量训练', () {
    for (final t in WorkoutActivityType.values) {
      expect(WorkoutActivityType.fromCode(t.code), t);
      expect(WorkoutActivityType.detect(t.label), t, reason: t.label);
    }
    for (final pair in [
      ('outdoor_running', 'running'),
      ('indoor_running', 'treadmill'),
      ('outdoor_hiking', 'hiking'),
      ('练背', 'back'),
      ('indoor_cycling', 'spinning'),
      ('indoor_cycle', 'spinning'),
      ('outdoor_cycle', 'cycling'),
      ('晨骑', 'cycling'),
      ('冬泳', 'swimming'),
      ('爬坡走', 'incline'),
      ('table_tennis', 'table_tennis'),
      ('badminton', 'badminton'),
      ('free_training', 'strength'),
      ('unknown', 'other'),
    ]) {
      expect(WorkoutActivityType.detect(pair.$1).code, pair.$2, reason: pair.$1);
    }
  });
  test('解析小米运动时保留平均和最高心率，缺测不推算', () {
    final results = XiaomiMiFitnessConnector.parseSportRecordsResponse({
      'result': {
        'sport_records': [
          for (final values in [
            {'avg_hrm': 131, 'max_hrm': 169},
            {'avg_hr': 131, 'max_hr': 169},
            {'avg_hrm': '132', 'max_hrm': '171'},
            {'avg_hrm': 0, 'max_hrm': -1},
            {},
          ])
            {
              'key': 'indoor_cycling',
              'time': 1730000000,
              'value': {'duration': 2400, ...values},
            },
        ],
      },
    });
    expect(results.first.activityType, 'spinning');
    expect(results.map((w) => w.avgHr), [131, 131, 132, null, null]);
    expect(results.map((w) => w.maxHr), [169, 169, 171, null, null]);
  });
  test('AI 修改保留未指定字段，拒绝无来源心率和非法字段', () {
    const old = WorkoutDraftAction(
      activityType: 'running',
      durationMinutes: 30,
      distanceMeters: 3500,
      caloriesKcal: 144,
      note: '测试',
    );
    final changed = WorkoutAdjustment.apply(
      old,
      '改成爬坡35分钟，平均心率132',
      '{"patch":{"activity_type":"incline","duration_minutes":35,"avg_hr":132}}',
    );
    expect(changed.activityType, 'incline');
    expect(changed.caloriesKcal, 144);
    expect(changed.note, '测试');
    expect(changed.avgHr, 132);
    for (final patch in [
      '{"patch":{"avg_hr":150}}',
      '{"patch":{"avg_hr":132,"max_hr":102}}',
      '{"patch":{"duration_minutes":0}}',
      '{"patch":{"id":"x"}}',
      '{"patch":{"activity_type":"x"}}',
    ]) {
      expect(() => WorkoutAdjustment.apply(old, '心率132最高102', patch), throwsException);
    }
  });
  test('原位修改手动记录，保留 ID 与日期，拒绝编辑同步记录', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final defaults = await ProfileRepository(db).ensureDefaults();
    final repo = SleepWorkoutRepository(db);
    final start = DateTime.utc(2026, 12, 30, 8);
    Future<String> save({WorkoutRecord? old, String? external}) => repo.recordWorkout(
      profileId: defaults.profileId,
      sourceId: defaults.manualSourceId,
      activityType: old == null ? WorkoutActivityType.running : WorkoutActivityType.incline,
      startAt: start,
      tzOffsetMinutes: 480,
      durationSeconds: 1800,
      avgHr: 135,
      maxHr: 165,
      replacing: old,
      externalId: external,
    );
    final id = await save();
    final original = (await repo.watchWorkouts(defaults.profileId).first).single;
    expect(await save(old: original), id);
    final changed = (await repo.watchWorkouts(defaults.profileId).first).single;
    expect(changed.activityType, 'incline');
    expect(changed.startAt, original.startAt);
    expect(changed.maxHr, 165);
    await save(external: 'mi_sport_demo');
    final synced = (await repo.watchWorkouts(defaults.profileId).first).firstWhere(
      (w) => w.externalId != null,
    );
    await expectLater(save(old: synced), throwsStateError);
  });
  testWidgets('表单选择爬坡并拦截矛盾的心率', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: TextButton(onPressed: () => showWorkoutEditor(ctx), child: const Text('打开')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workout-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '爬坡'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutPicker), findsNothing);
    expect(find.text('爬坡'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '时长（分钟）*'), '30');
    await tester.enterText(find.widgetWithText(TextField, '平均心率 (bpm)'), '143');
    await tester.enterText(find.widgetWithText(TextField, '最高心率 (bpm)'), '125');
    await tester.tap(find.text('保存运动'));
    await tester.pumpAndSettle();
    expect(find.text('最高心率不能低于平均心率'), findsOneWidget);
  });
  testWidgets('窄屏搜索并选择运动', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: WorkoutPicker(selected: WorkoutActivityType.running)),
      ),
    );
    await tester.enterText(find.byType(TextField), '练背');
    await tester.pump();
    expect(find.text('背部训练'), findsOneWidget);
    expect(find.text('跑步'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
