import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/theme/app_theme.dart';
import 'package:pulse_log/core/widgets/pulse_ui.dart';
import 'package:pulse_log/features/vitals/recent_vital_feed.dart';
import 'package:pulse_log/features/vitals/vital_day.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';
import 'package:pulse_log/features/vitals/vitals_screen.dart';

VitalRecord _sample(
  int minute, {
  int offset = 480,
  String profile = 'p',
  String source = 'watch',
  String metric = 'spo2',
  String unit = '%',
  double value = 97,
  bool manual = false,
  String? group,
  String? name,
}) {
  final id = name ?? 'sample$minute';
  return VitalRecord(
    id: id,
    createdAt: 0,
    updatedAt: 0,
    syncVersion: 0,
    deviceId: 'test',
    profileId: profile,
    sourceId: source,
    metricType: metric,
    unit: unit,
    note: '',
    valueNum: value,
    measurementGroupId: group,
    externalId: manual ? null : id,
    recordedAt: DateTime.utc(2026, 12, 30, 16, minute).millisecondsSinceEpoch,
    tzOffsetMinutes: offset,
  );
}

class _SampleStore extends Fake implements VitalsRepository {
  _SampleStore(this.samples) {
    changes.onListen = () => changes.add(samples);
  }
  final List<VitalRecord> samples;
  final changes = StreamController<List<VitalRecord>>.broadcast();
  String? deleted;

  @override
  Future<void> softDeleteBloodPressureGroup(String groupId) async {
    deleted = groupId;
    changes.add(samples.where((r) => r.measurementGroupId != groupId).toList());
  }

  @override
  Future<void> restoreBloodPressureGroup(String groupId) async {
    if (deleted == groupId) changes.add(samples);
  }

  @override
  Future<void> softDeleteVital(String id) async {
    deleted = id;
    changes.add(samples.where((r) => r.id != id).toList());
  }

  @override
  Future<void> restoreVital(String id) async {
    if (deleted == id) changes.add(samples);
  }
}

void main() {
  test('高频同步按完整记录日取数，不截断 60 条以外的记录，软删除和撤销会刷新范围', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final defaults = await ProfileRepository(db).ensureDefaults();
    final repo = VitalsRepository(db);
    final profile = defaults.profileId;
    VitalRecord reading(int minute, {bool manual = false}) =>
        _sample(minute, source: defaults.manualSourceId, profile: profile, manual: manual);
    await db.batch(
      (b) => b.insertAll(db.vitalRecords, [
        reading(-7200),
        reading(-1),
        reading(1, manual: true),
        for (int i = 0; i < 144; i++) reading(i * 10),
      ]),
    );
    final list = await repo.watchRecentDays(profile, days: 2).first;
    expect(list.length, 146);
    expect(list.last.id, 'sample-1');
    expect(groupSyncedVitals(list).values.first.length, 144);
    final today = await repo.watchRecentDays(profile, days: 1).first;
    expect(today.first.id, 'sample1430');
    expect(today.last.id, 'sample0');
    expect(today.any((r) => r.externalId == null), isTrue);
    await repo.softDeleteVital('sample1430');
    expect((await repo.watchRecentDays(profile).first).first.id, 'sample1420');
    await repo.restoreVital('sample1430');
    expect((await repo.watchRecentDays(profile).first).length, 147);
  });

  test('测量地跨日、设备、指标、单位分开，手录不合并', () {
    final days = groupSyncedVitals([
      _sample(1),
      _sample(0),
      _sample(0, offset: 479, name: 'before'),
      _sample(2, source: 'other'),
      _sample(3, metric: 'resting_hr', unit: 'bpm'),
      _sample(4, unit: 'other'),
      _sample(5, manual: true),
      _sample(6, metric: 'systolic_bp', group: 'bp'),
    ]);
    expect(days.length, 5);
    expect(days.values.first.map((r) => r.id), ['sample1', 'sample0']);
    expect(days.keys.first.date, DateTime.utc(2026, 12, 31));
    expect(days.keys.elementAt(1).date, DateTime.utc(2026, 12, 30));
  });

  testWidgets('摘要仅可点开，明细按时间倒序，手录和成组血压不被挤掉', (t) async {
    t.view.physicalSize = const Size(360, 1040);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final records = [
      for (int i = 99; i >= 0; i--) _sample(i * 5, value: i == 0 ? 94 : 97),
      _sample(0, manual: true, value: 96, name: 'manual'),
      _sample(
        0,
        manual: true,
        group: 'g',
        name: 'sys',
        metric: 'systolic_bp',
        unit: 'mmHg',
        value: 120,
      ),
      _sample(
        0,
        manual: true,
        group: 'g',
        name: 'dia',
        metric: 'diastolic_bp',
        unit: 'mmHg',
        value: 80,
      ),
    ];
    final store = _SampleStore(records);
    addTearDown(store.changes.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          vitalsRepositoryProvider.overrideWithValue(store),
          recentVitalsProvider.overrideWith((ref) => Stream.value(records)),
          metricVitalsProvider.overrideWith((ref) => Stream.value(const [])),
          vitalWindowProvider.overrideWith((ref, window) => store.changes.stream),
          dataSourcesStreamProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: AppTheme.build(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const VitalsScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(VitalDayTile), findsOneWidget);
    expect(find.text('最新血氧'), findsOneWidget);
    expect(find.text('08:15 · 100 次'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('血氧，.*最新 08:15，97%，100 次，范围 94–97%，查看明细')), findsOneWidget);
    final trace = t.widget<MiniLineSparkline>(find.byType(MiniLineSparkline));
    expect(trace.values.length, lessThanOrEqualTo(14));
    expect(trace.values.first, 94);
    expect(trace.values.last, 97);
    expect(trace.timestamps, orderedEquals([...trace.timestamps]..sort()));
    expect(find.text('血氧 · 96%'), findsOneWidget);
    expect(find.text('血压 · 120/80 mmHg'), findsOneWidget);
    expect(
      find.ancestor(of: find.byType(VitalDayTile), matching: find.byType(Dismissible)),
      findsNothing,
    );
    await t.ensureVisible(find.byType(VitalDayTile));
    await t.tap(find.byType(VitalDayTile));
    await t.pumpAndSettle();
    expect(find.text('血氧明细'), findsOneWidget);
    expect(find.text('共 100 次 · 范围 94–97%'), findsOneWidget);
    Finder sampleTime(String time) =>
        find.descendant(of: find.byType(Dismissible), matching: find.text(time));
    expect(t.getTopLeft(sampleTime('08:15')).dy, lessThan(t.getTopLeft(sampleTime('08:10')).dy));
    expect(find.byKey(const ValueKey('sample_sample0')), findsNothing);
    await t.drag(sampleTime('08:15'), const Offset(-320, 0));
    await t.pumpAndSettle();
    expect(store.deleted, 'sample495');
    expect(find.text('共 99 次 · 范围 94–97%'), findsOneWidget);
    await t.tap(find.text('撤销'));
    await t.pumpAndSettle();
    expect(sampleTime('08:15'), findsOneWidget);
    expect(find.text('共 100 次 · 范围 94–97%'), findsOneWidget);
    await t.scrollUntilVisible(sampleTime('00:00'), 600);
    expect(find.text('94%'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.byType(VitalDayTile), findsOneWidget);
  });

  testWidgets('按日对齐血氧及最低心率，缺测保留位置，单次读数也能进明细删除和撤销', (t) async {
    final heart = _sample(80, metric: 'daily_min_hr', unit: 'bpm', value: 58);
    final older = _sample(-10, metric: 'daily_min_hr', unit: 'bpm', value: 54);
    final records = [_sample(200), heart, _sample(0, value: 94), older];
    final store = _SampleStore(records);
    addTearDown(store.changes.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          vitalsRepositoryProvider.overrideWithValue(store),
          recentVitalsProvider.overrideWith((ref) => Stream.value(records)),
          vitalWindowProvider.overrideWith((ref, window) => store.changes.stream),
          dataSourcesStreamProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: Scaffold(body: RecentVitalFeed())),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('最低心率'), findsOneWidget);
    expect(find.text('最新血氧'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.byType(MiniLineSparkline), findsOneWidget);
    final first = find.byKey(ValueKey(syncedVitalDay(heart)!));
    final last = find.byKey(ValueKey(syncedVitalDay(older)!));
    final ox = find.byKey(ValueKey(syncedVitalDay(records.first)!));
    expect(t.getTopLeft(first).dy, t.getTopLeft(ox).dy);
    expect(t.getTopLeft(last).dx, t.getTopLeft(first).dx);
    expect(t.getTopLeft(last).dy, greaterThan(t.getTopLeft(first).dy));
    expect(find.byType(Dismissible), findsNothing);
    await t.tap(first);
    await t.pumpAndSettle();
    expect(find.text('每日最低心率明细'), findsOneWidget);
    expect(find.text('58 bpm'), findsOneWidget);
    expect(find.text('54 bpm'), findsNothing);
    expect(find.byType(MiniLineSparkline), findsNothing);
    await t.drag(find.text('58 bpm'), const Offset(-700, 0));
    await t.pumpAndSettle();
    expect(store.deleted, heart.id);
    expect(find.text('当天暂无记录'), findsOneWidget);
    await t.tap(find.text('撤销'));
    await t.pumpAndSettle();
    expect(find.text('58 bpm'), findsOneWidget);
  });

  testWidgets('窄屏大字号下两台设备各占一行，静息和最低心率不混合', (t) async {
    t.view.physicalSize = const Size(320, 960);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final records = [
      _sample(20),
      _sample(18, metric: 'daily_min_hr', unit: 'bpm', value: 55),
      _sample(17, metric: 'resting_hr', unit: 'bpm', value: 65),
      _sample(16, source: 'band', value: 99),
      _sample(15, value: 90),
    ];
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          recentVitalsProvider.overrideWith((ref) => Stream.value(records)),
          dataSourcesStreamProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(
          theme: AppTheme.build(Brightness.dark),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.4), disableAnimations: true),
            child: child!,
          ),
          home: const Scaffold(
            body: Padding(padding: EdgeInsets.all(18), child: RecentVitalFeed()),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('静息心率'), findsOneWidget);
    expect(find.text('最低心率'), findsOneWidget);
    expect(find.text('设备 1'), findsOneWidget);
    expect(find.text('设备 2'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(2));
    expect(find.byType(VitalDayTile), findsNWidgets(4));
    expect(find.bySemanticsLabel(RegExp('血氧，.*设备 1，最新 00:20，97%，2 次，范围 90–97%')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('血氧，.*设备 2，最新 00:16，99%')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('同日手录与成组血压仍可分别左滑和撤销，不影响设备读数', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final store = _SampleStore([
      _sample(260, manual: true, value: 96, name: 'hand'),
      _sample(83),
      _sample(
        50,
        metric: 'systolic_bp',
        unit: 'mmHg',
        value: 120,
        group: 'bp',
        name: 'sys',
        manual: true,
      ),
      _sample(
        50,
        metric: 'diastolic_bp',
        unit: 'mmHg',
        value: 80,
        group: 'bp',
        name: 'dia',
        manual: true,
      ),
      _sample(10),
    ]);
    addTearDown(store.changes.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          vitalsRepositoryProvider.overrideWithValue(store),
          recentVitalsProvider.overrideWith((ref) => store.changes.stream),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Padding(padding: EdgeInsets.all(18), child: RecentVitalFeed()),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final swipeRows = find.descendant(
      of: find.byType(RecentVitalFeed),
      matching: find.byType(Dismissible),
    );
    for (final (label, id) in [('血氧 · 96%', 'hand'), ('血压 · 120/80 mmHg', 'bp')]) {
      await t.drag(find.text(label), const Offset(-285, 0));
      await t.pumpAndSettle();
      expect(store.deleted, id);
      expect(find.text(label), findsNothing);
      expect(find.byType(VitalDayTile), findsOneWidget);
      expect(swipeRows, findsOneWidget);
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(swipeRows, findsNWidgets(2));
    }
  });
}
