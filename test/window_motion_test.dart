import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/widgets/action_motion.dart';
import 'package:pulse_log/core/widgets/pulse_ui.dart';
import 'package:pulse_log/core/widgets/scene_art.dart';
import 'package:pulse_log/features/vitals/vital_scene.dart';
import 'package:pulse_log/features/daily_habits/sleep_panel.dart';
import 'package:pulse_log/features/daily_habits/sky_scene.dart';
import 'package:pulse_log/features/vitals/vital_models.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_workout_models.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_workout_repository.dart';

import 'sleep_motion_test.dart' show sampleNight;

void main() {
  test('体征按记录地跨日和软删除过滤，历史 BMI 保留更早的身高', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final profile = await ProfileRepository(db).ensureDefaults();
    final id = profile.profileId;
    final repo = VitalsRepository(db);
    final day = DateTime.utc(2026, 5, 4);
    Future<String> add(int hour, int offset, {bool height = false}) => repo.recordVital(
      profileId: id,
      sourceId: profile.manualSourceId,
      metricType: height ? 'height' : 'weight',
      value: height ? 172 : 61,
      unit: height ? 'cm' : 'kg',
      recordedAt: day.add(Duration(hours: hour)),
      tzOffsetMinutes: offset,
    );
    final height = await add(-240, 0, height: true);
    final prior = await add(-9, 480);
    final early = await add(-8, 480);
    await add(16, 480);
    final late = await add(26, -180);
    await repo.softDeleteVital(await add(12, 0));
    expect((await repo.watchTimeline(id, day: day).first).map((r) => r.id), [late, early]);
    expect((await repo.watchTimeline(id, limit: 2).first).last.id, late);
    expect((await repo.watchWeightTrend(id, day).first).map((r) => r.id), [late, early, prior]);
    final bmi = await repo.watchMetric(id, VitalMetricKind.bmi, day.millisecondsSinceEpoch).first;
    expect(bmi.map((r) => r.id), contains(height));
    expect(bmi.map((r) => r.id), isNot(contains(prior)));
    expect(await repo.watchMetric(id, VitalMetricKind.spo2, null).first, isEmpty);
  });
  test('七天窗口分别使用醒来和运动开始的当地时间', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final d = await ProfileRepository(db).ensureDefaults();
    final repo = SleepWorkoutRepository(db);
    final end = DateTime.utc(2026, 5, 8);
    for (final hours in [-153, -152, 15, 16]) {
      final ts = end.add(Duration(hours: hours));
      await repo.recordSleep(
        profileId: d.profileId,
        sourceId: d.manualSourceId,
        startAt: ts.subtract(const Duration(hours: 7)),
        endAt: ts,
        startTzOffsetMinutes: 0,
        endTzOffsetMinutes: 480,
      );
      await repo.recordWorkout(
        profileId: d.profileId,
        sourceId: d.manualSourceId,
        activityType: WorkoutActivityType.walking,
        startAt: ts,
        tzOffsetMinutes: 480,
        durationSeconds: 300,
      );
    }
    expect(
      (await repo.watchSleep(d.profileId, weekEnd: end).first).map(
        (s) => sleepWakeLocalDate(s).day,
      ),
      [8, 2],
    );
    expect(
      (await repo.watchWorkouts(d.profileId, weekEnd: end).first).map(
        (r) => workoutStartLocal(r).day,
      ),
      [8, 2],
    );
  });
  testWidgets('首次进入才挂载，切回保留状态', (t) async {
    final built = <int>{};
    Widget app(int current) => MaterialApp(
      home: AnimatedTabStack(
        index: current,
        children: [
          for (var i = 0; i < 5; i++)
            Builder(
              builder: (_) {
                built.add(i);
                return Text('页面$i');
              },
            ),
        ],
      ),
    );
    await t.pumpWidget(app(0));
    expect(built, {0});
    final original = t.element(find.text('页面0'));
    await t.pumpWidget(app(3));
    expect(built, {0, 3});
    await t.pumpWidget(app(0));
    await t.pumpAndSettle();
    expect(t.element(find.text('页面0')), same(original));
  });
  testWidgets('睡眠历史按需展开，全部记录可访问', (t) async {
    final day = DateTime.now();
    final logs = List.generate(
      18,
      (i) => sampleNight(day.subtract(Duration(days: i)), 6).copyWith(id: 's$i'),
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SleepPanel(end: day, sessions: logs, onRemove: (_) {}),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(Dismissible), findsNWidgets(16));
    await t.ensureVisible(find.text('更多睡眠'));
    await t.tap(find.text('更多睡眠'));
    await t.pumpAndSettle();
    expect(find.byType(Dismissible), findsNWidgets(18));
  });
  testWidgets('饮水保存取消不反馈，成功后静止', (t) async {
    bool saved = false;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WaterWaveHeroCard(currentMl: 500, goalMl: 2000, onQuickAdd: (_) async => saved),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('+200'));
    await t.pump();
    expect(find.text('+200 ml'), findsNothing);
    saved = true;
    await t.tap(find.text('+200'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('+200 ml'), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('+200 ml'), findsNothing);
    expect(t.binding.transientCallbackCount, 0);
  });
  testWidgets('山林入场后停止通知重绘，天空独立运行并在结束后静止', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Center(child: SkyScene(night: true, child: SizedBox(width: 320, height: 160))),
      ),
    );
    final layers = t
        .widgetList<CustomPaint>(
          find.descendant(of: find.byType(SkyScene), matching: find.byType(CustomPaint)),
        )
        .toList();
    expect(layers, hasLength(2));
    int sky = 0, terrain = 0;
    void onSky() => sky++;
    void onTerrain() => terrain++;
    layers.first.painter!.addListener(onSky);
    layers.last.painter!.addListener(onTerrain);
    await t.pump(const Duration(milliseconds: 1250));
    expect(terrain, greaterThan(0));
    final oldTerrain = terrain, oldSky = sky;
    await t.pump(const Duration(milliseconds: 500));
    expect(sky, greaterThan(oldSky));
    expect(terrain, oldTerrain);
    layers.first.painter!.removeListener(onSky);
    layers.last.painter!.removeListener(onTerrain);
    await t.pumpAndSettle();
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('减少动态效果时场景和同步状态静止', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Column(
            children: [
              VitalScene(
                metric: VitalMetricKind.weight,
                kg: 72,
                child: SizedBox(width: 320, height: 132),
              ),
              SceneArt(Scene.archive, child: SizedBox(width: 320, height: 132)),
              SceneArt(Scene.meal, child: CaptureFocus(child: SizedBox.square(dimension: 90))),
              ChartReveal(child: SizedBox(width: 290, height: 80)),
              ActivityIcon(Activity.syncing, color: Colors.blue),
              ActivityIcon(Activity.thinking, color: Colors.blue),
            ],
          ),
        ),
      ),
    );
    await t.pump();
    expect(t.binding.transientCallbackCount, 0);
  });
}
