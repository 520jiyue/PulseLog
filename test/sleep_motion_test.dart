import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:pulse_log/features/daily_habits/sleep_panel.dart';
import 'package:pulse_log/features/workouts_sleep/sleep_metrics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/features/daily_habits/week_bars.dart';

SleepSession sampleNight(DateTime end, int index) {
  final minutes = [415, 452, 380, 480, 432, 403, 460][index];
  final wake = DateTime.utc(end.year, end.month, end.day - 6 + index, 7, 20);
  return SleepSession(
    id: 'test-$index',
    createdAt: 0,
    updatedAt: 0,
    syncVersion: 1,
    deviceId: 'fixture',
    profileId: 'fixture',
    sourceId: 'fixture',
    startAt: wake.subtract(Duration(minutes: minutes + 10)).millisecondsSinceEpoch,
    endAt: wake.millisecondsSinceEpoch,
    tzOffsetMinutes: 0,
    endOffsetMinutes: 0,
    sleepType: 'main',
    totalMinutes: minutes,
    deepMinutes: 80 + index * 2,
    lightMinutes: minutes - 150 - index * 2,
    remMinutes: 70,
    awakeMinutes: 10,
  );
}

void main() {
  testWidgets('主睡眠分期点选、信号展开、午睡与按天切换', (tester) async {
    final day = DateTime.now();
    final night = sampleNight(day, 5).copyWith(
      stagesJson: Value(
        SleepMetrics.encode({
          'avg_hr': 67,
          'min_hr': 52,
          'max_hr': 88,
          'avg_spo2': 97,
          'awake_count': 2,
        }),
      ),
    );
    final nap = sampleNight(day, 6).copyWith(
      sleepType: 'nap',
      totalMinutes: 22,
      deepMinutes: 0,
      lightMinutes: 0,
      remMinutes: 0,
      awakeMinutes: 0,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: SizedBox(
              width: 320,
              child: ListView(
                children: [
                  SleepPanel(end: day, sessions: [nap, night], onRemove: (_) {}),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('深睡'), findsOneWidget);
    await tester.tap(find.text('深睡'));
    await tester.pumpAndSettle();
    expect(find.text('22%'), findsOneWidget);
    final hr = find.text('67 bpm');
    await tester.ensureVisible(hr);
    await tester.tap(hr);
    await tester.pumpAndSettle();
    expect(find.textContaining('52–88'), findsOneWidget);
    await tester.tap(find.text('今天'));
    await tester.pumpAndSettle();
    expect(find.text('深睡'), findsNothing);
    expect(find.textContaining('午睡'), findsWidgets);
    await tester.tap(find.byTooltip('查看整周'));
    await tester.pumpAndSettle();
    expect(find.text('深睡'), findsOneWidget);
  });

  for (final reduced in [true, false]) {
    testWidgets('睡眠图分次升起并支持减少动画 $reduced', (tester) async {
      final end = DateTime(2026, 12, 30);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: WeekBars.sleep(end: end, logs: List.generate(6, (i) => sampleNight(end, i))),
            ),
          ),
        ),
      );
      double fill(int i) =>
          tester.widget<FractionallySizedBox>(find.byKey(ValueKey('week-fill-$i'))).heightFactor!;
      await tester.pump(const Duration(milliseconds: 50));
      if (reduced) {
        expect(fill(3), 1);
      } else {
        expect(fill(0), greaterThan(0));
        expect(fill(3), 0);
      }
      await tester.pump(const Duration(milliseconds: 700));
      expect(fill(3), 1);
      expect(fill(6), 0);
      await tester.tap(find.byKey(const ValueKey('week-fill-3')));
      await tester.pumpAndSettle();
      expect(find.byTooltip('查看整周'), findsOneWidget);
      await tester.tap(find.byTooltip('查看整周'));
      await tester.pumpAndSettle();
      expect(find.text('7天均值 · 主睡眠'), findsOneWidget);
    });
  }
}
