import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/theme/app_theme.dart';
import 'package:pulse_log/features/daily_habits/daily_habits_repository.dart';
import 'package:pulse_log/features/daily_habits/water_history.dart';
import 'package:pulse_log/features/timeline/timeline_screen.dart';
import 'package:pulse_log/features/vitals/vital_day.dart';

WaterLog _water(
  String id,
  DateTime time,
  int ml, {
  String type = 'water',
  String note = '',
  int offset = 0,
  String profile = 'p',
}) => WaterLog(
  id: id,
  createdAt: 0,
  updatedAt: 0,
  syncVersion: 0,
  deviceId: 'd',
  profileId: profile,
  drinkType: type,
  amountMl: ml,
  recordedAt: time.millisecondsSinceEpoch,
  tzOffsetMinutes: offset,
  note: note,
);

class _WaterStore extends Fake implements DailyHabitsRepository {
  _WaterStore(this.logs) {
    changes.onListen = () => changes.add(logs);
  }
  final List<WaterLog> logs;
  final changes = StreamController<List<WaterLog>>.broadcast();
  String? deleted;

  @override
  Future<void> softDeleteWater(String id) async {
    deleted = id;
    changes.add(logs.where((log) => log.id != id).toList());
  }

  @override
  Future<void> restoreWater(String id) async {
    if (deleted == id) changes.add(logs);
  }
}

void main() {
  test('按记录所在地的完整天分页，跨日、高频同分、删除和撤销不丢失数量', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final profile = (await ProfileRepository(db).ensureDefaults()).profileId;
    final repo = DailyHabitsRepository(db);
    final start = DateTime.utc(2026, 12, 30, 16);
    await db.batch(
      (b) => b.insertAll(db.waterLogs, [
        for (int i = 0; i < 53; i++) _water('w$i', start, 100, offset: 480, profile: profile),
        _water(
          'tea',
          start.add(const Duration(hours: 2)),
          250,
          offset: 480,
          type: 'tea',
          profile: profile,
        ),
        _water('yesterday', start, 200, offset: 479, profile: profile),
        _water('older', start.subtract(const Duration(days: 9)), 300, profile: profile),
      ]),
    );
    Future<List<WaterDay>> recent(int days) async =>
        WaterDay.group(await repo.watchRecentWaterDays(profile, days: days).first);
    final days = await recent(2);
    expect(days.length, 2);
    expect(days.first.date, DateTime.utc(2026, 12, 31));
    expect(days.first.logs.length, 54);
    expect(days.first.hours[0], 5300);
    expect(days.first.hours[2], 250);
    expect(days.first.total, 5550);
    expect(days.last.total, 200);
    expect((await recent(7)).length, 3);
    await repo.softDeleteWater('tea');
    expect((await recent(1)).single.total, 5300);
    await repo.restoreWater('tea');
    expect((await recent(1)).single.total, 5550);
  });

  for (final reduced in [false, true]) {
    testWidgets('减少动画 $reduced 时同分钟同饮品折叠，展开只删除指定一笔，撤销恢复合计和备注', (t) async {
      t.view.physicalSize = const Size(340, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final time = DateTime.utc(2026, 12, 29, 17, 1);
      final store = _WaterStore([
        _water('w1', time, 200),
        _water('w2', time, 300, note: '杯子'),
        _water('w3', time, 500),
        _water('tea', time, 150, type: 'tea'),
        _water('early', time.subtract(const Duration(minutes: 1)), 100),
      ]);
      addTearDown(store.changes.close);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            dailyHabitsRepositoryProvider.overrideWithValue(store),
            waterWindowProvider.overrideWith((_, _) => store.changes.stream),
          ],
          child: MaterialApp(
            theme: AppTheme.build(Brightness.dark),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.3), disableAnimations: reduced),
              child: child!,
            ),
            home: Scaffold(
              body: WaterHistory(logs: store.logs, limit: 7, onMore: () {}),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('1250'), findsOneWidget);
      expect(find.byType(Dismissible), findsNothing);
      await t.tap(find.text('1250'));
      await t.pumpAndSettle();
      expect(find.text('饮水明细'), findsOneWidget);
      expect(find.text('1250 ml · 5 次'), findsOneWidget);
      expect(find.text('1000 ml'), findsOneWidget);
      expect(find.text('茶'), findsOneWidget);
      expect(find.text('杯子'), findsNothing);
      await t.tap(find.text('×3'));
      await t.pumpAndSettle();
      expect(find.text('杯子'), findsOneWidget);
      await t.drag(find.text('300 ml'), const Offset(-295, 0));
      await t.pumpAndSettle();
      expect(store.deleted, 'w2');
      expect(find.text('950 ml · 4 次'), findsOneWidget);
      expect(find.text('×2'), findsOneWidget);
      await t.tap(find.text('撤销'));
      await t.pumpAndSettle();
      expect(find.text('1250 ml · 5 次'), findsOneWidget);
      expect(find.text('杯子'), findsOneWidget);
    });
  }
  testWidgets('今日记录中高频读数和多杯水各显示一次，保留手录、跳转和全部日期', (t) async {
    t.view.physicalSize = const Size(402, 1150);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final day = DateTime.utc(now.year, now.month, now.day);
    final vitals = [
      for (int i = 86; i >= 0; i--)
        VitalRecord(
          id: 'v$i',
          sourceId: 's',
          externalId: i == 0 ? null : 'w$i',
          createdAt: 0,
          updatedAt: 0,
          syncVersion: 0,
          deviceId: 'd',
          profileId: 'p',
          metricType: 'spo2',
          valueNum: i == 86 ? 99 : 95,
          unit: '%',
          note: '',
          recordedAt: day.add(Duration(minutes: i)).millisecondsSinceEpoch,
          tzOffsetMinutes: 0,
        ),
    ];
    final drinks = [_water('a', day, 300), _water('b', day, 350)];
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          appBootstrapProvider.overrideWith((_) => Completer<AppBootstrap>().future),
          vitalWindowProvider.overrideWith((_, _) => Stream.value(vitals)),
          vitalDaysProvider.overrideWith((_, _) => Stream.value(vitals)),
          waterWindowProvider.overrideWith((_, _) => Stream.value(drinks)),
          waterDaysProvider.overrideWith(
            (_, _) =>
                Stream.value([...drinks, _water('c', day.subtract(const Duration(days: 1)), 100)]),
          ),
        ],
        child: MaterialApp(theme: AppTheme.build(Brightness.light), home: const TimelineScreen()),
      ),
    );
    // The date and hydration controls are usable before the history is laid out.
    expect(find.text('+200'), findsOneWidget);
    expect(find.text('今日记录'), findsNothing);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('今日记录'));
    await t.pumpAndSettle();
    expect(find.text('86 次'), findsOneWidget);
    expect(find.text('血氧'), findsNWidgets(2));
    expect(find.text('95%'), findsOneWidget);
    expect(find.text('650 ml'), findsWidgets);
    expect(find.byType(VitalSampleTrace), findsOneWidget);
    await t.ensureVisible(find.text('86 次'));
    await t.tap(find.text('86 次'));
    await t.pumpAndSettle();
    expect(find.text('血氧明细'), findsOneWidget);
    expect(find.text('共 86 次 · 范围 95–99%'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('记录范围'));
    await t.pumpAndSettle();
    await t.tap(find.text('全部记录').last);
    await t.pumpAndSettle();
    expect(find.text('86 次'), findsOneWidget);
    expect(find.text('+100 ml'), findsOneWidget);
    expect(find.text('加载更多记录'), findsNothing);
  });
}
