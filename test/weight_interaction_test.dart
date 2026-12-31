import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/widgets/pulse_ui.dart';
import 'package:pulse_log/features/vitals/vital_form_screen.dart';
import 'package:pulse_log/features/vitals/vital_models.dart';
import 'package:pulse_log/features/vitals/vital_scene.dart';
import 'package:pulse_log/features/vitals/vitals_screen.dart';
import 'package:pulse_log/features/vitals/weight_trace.dart';

VitalRecord _weight(double kg, int days) {
  final ms = DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch;
  return VitalRecord(
    id: 'w$days',
    createdAt: ms,
    updatedAt: ms,
    syncVersion: 0,
    deviceId: 'test',
    profileId: 'p',
    sourceId: 's',
    metricType: 'weight',
    valueNum: kg,
    unit: 'kg',
    recordedAt: ms,
    tzOffsetMinutes: 0,
    note: '',
  );
}

final _trace = find.byKey(const ValueKey('weight-trace'));
final _ruler = find.byKey(const ValueKey('weight-ruler'));
final _number = find.byKey(const ValueKey('weight-number'));
void main() {
  testWidgets('体重图按时间定位，点选和拖动更新读数，返回最新保持布局稳定', (t) async {
    // Both the chart and the feed must be on screen to check widget reuse.
    t.view.physicalSize = const Size(412, 1030);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final records = [_weight(63, 1), _weight(65, 10), _weight(64, 11)];
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          metricVitalsProvider.overrideWith((ref) => Stream.value(records)),
          recentVitalsProvider.overrideWith((ref) => Stream.value(records)),
        ],
        child: const MaterialApp(home: VitalsScreen()),
      ),
    );
    await t.pumpAndSettle();
    double? kg() => t.widget<ScaleFace>(find.byType(ScaleFace)).kg;
    expect(kg(), 63);
    final rect = t.getRect(_trace);
    final graph = t.widget<WeightTrace>(find.byType(WeightTrace));
    final feed = t.widget<GroupedListCard>(find.byType(GroupedListCard));
    final x = 40 + (rect.width - 56) * .1;
    await t.tapAt(rect.centerLeft + Offset(x, 0));
    await t.pumpAndSettle();
    expect(kg(), 65);
    expect(t.getRect(_trace), rect);
    await t.tap(find.byKey(const ValueKey('weight-latest')));
    await t.pumpAndSettle();
    expect(kg(), 63);
    final gesture = await t.startGesture(rect.centerRight - const Offset(23, 0));
    await gesture.moveBy(const Offset(-46, 0));
    await gesture.moveTo(rect.centerLeft + const Offset(40, 0));
    await gesture.up();
    await t.pumpAndSettle();
    expect(kg(), 64);
    expect(t.widget<WeightTrace>(find.byType(WeightTrace)), same(graph));
    expect(t.widget<GroupedListCard>(find.byType(GroupedListCard)), same(feed));
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('相同时间或单次体重仍可显示，纵向滚动不误选', (t) async {
    final cursor = ValueNotifier<int?>(null);
    addTearDown(cursor.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    for (final count in [1, 3]) {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                SizedBox(
                  height: 184,
                  child: WeightTrace(
                    points: List.generate(
                      count,
                      (i) => const TrendPoint(timestampMs: 100, tzOffsetMinutes: 0, value: 56),
                    ),
                    selection: cursor,
                  ),
                ),
                const SizedBox(height: 1200),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.drag(_trace, const Offset(0, -115));
      await t.pumpAndSettle();
      expect(scroll.offset, greaterThan(0));
      expect(cursor.value, isNull);
      scroll.jumpTo(0);
      await t.pumpAndSettle();
    }
  });

  testWidgets('体重刻度尺不自动填入上次记录，加减精度和指标草稿独立', (t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          weightTrendProvider.overrideWith(
            (ref, day) => Stream.value([_weight(98, -1), _weight(66.2, 1)]),
          ),
        ],
        child: const MaterialApp(home: VitalFormScreen()),
      ),
    );
    await t.pumpAndSettle();
    String value() => t.widget<TextField>(_number).controller!.text;
    expect(value(), isEmpty);
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(find.text('请输入有效的体重'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('weight-previous')));
    await t.pumpAndSettle();
    expect(value(), '66.2');
    expect(find.text('请输入有效的体重'), findsNothing);
    await t.tap(find.byTooltip('增加 0.1 千克'));
    await t.pumpAndSettle();
    expect(value(), '66.3');
    await t.tap(find.byTooltip('减少 0.1 千克'));
    await t.pumpAndSettle();
    expect(value(), '66.2');
    await t.drag(_ruler, const Offset(-88, 0));
    await t.pumpAndSettle();
    expect(double.parse(value()), greaterThan(66.2));
    await t.enterText(_number, '70.5');
    await t.tap(find.text('身高').first);
    await t.pumpAndSettle();
    expect(find.text('70.5'), findsNothing);
    await t.tap(find.text('体重').first);
    await t.pumpAndSettle();
    expect(value(), '70.5');
  });

  testWidgets('无历史时键盘可输入，减少动画下刻度尺与分段条静止', (t) async {
    t.view.physicalSize = const Size(336, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      ProviderScope(
        overrides: [weightTrendProvider.overrideWith((ref, day) => Stream.value([]))],
        child: const MaterialApp(
          home: MediaQuery(data: MediaQueryData(disableAnimations: true), child: VitalFormScreen()),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('weight-previous')), findsNothing);
    await t.enterText(_number, '72.6');
    await t.pump();
    expect(t.widget<TextField>(_number).controller!.text, '72.6');
    await t.tap(find.byTooltip('减少 0.1 千克'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(_number).controller!.text, '72.5');
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets('周历切换不会重复选中，开关分段后可反向切回', (t) async {
    final today = WeekDatePicker.dateOnly(DateTime.now());
    var calls = 0;
    var selected = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, update) {
              return Column(
                children: [
                  WeekDatePicker(selectedDay: today, onSelectDay: (day) => calls++),
                  PillSegmentBar<int>(
                    items: const [(0, '按天'), (1, '按周')],
                    selected: selected,
                    onSelected: (i) => update(() => selected = i),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('${today.day}').first);
    await t.pump();
    expect(calls, 0);
    await t.tap(find.text('按周'));
    await t.pump(const Duration(milliseconds: 60));
    expect(selected, 1);
    await t.tap(find.text('按天'));
    await t.pumpAndSettle();
    expect(selected, 0);
  });
}
