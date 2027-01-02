import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/core/theme/app_theme.dart';
import 'package:pulse_log/core/widgets/pulse_ui.dart';
import 'package:pulse_log/features/daily_habits/daily_screen.dart';
import 'package:pulse_log/features/daily_habits/habit_summaries.dart';
import 'package:pulse_log/features/settings_backup/archive_shortcut.dart';
import 'package:pulse_log/features/settings_backup/profile_screen.dart';
import 'package:pulse_log/features/timeline/doctor_review_screen.dart';
import 'package:pulse_log/features/vitals/vitals_screen.dart';

void main() {
  testWidgets('生活、体征、档案使用相同页边距和标题基线，快捷入口可打开', (t) async {
    t.view.physicalSize = const Size(392, 850);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final container = ProviderContainer(
      overrides: [
        appBootstrapProvider.overrideWith((_) => Completer<AppBootstrap>().future),
        keyStoreProvider.overrideWithValue(InMemoryKeyStore()),
      ],
    );
    addTearDown(container.dispose);
    Future<void> page(Widget home, {bool narrow = false}) async {
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.build(narrow ? Brightness.dark : Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: narrow,
                textScaler: TextScaler.linear(narrow ? 1.3 : 1),
              ),
              child: child!,
            ),
            home: home,
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    final heading = find.descendant(of: find.byType(AppBar), matching: find.byType(Text));
    double? y;
    for (final home in const [DailyScreen(), VitalsScreen(), ProfileScreen()]) {
      await page(home);
      final title = t.getRect(heading.first);
      y ??= title.center.dy;
      expect(title.left, 18);
      expect(title.center.dy, y);
      if (home is! ProfileScreen) {
        final button = t.getRect(find.byType(PulseAddButton));
        expect(button.right, 392 - 18);
        expect(button.center.dy, y);
        final tabs = t.getRect(
          home is DailyScreen ? find.byType(HabitTabs) : find.byType(PillSegmentBar<int>),
        );
        expect(tabs, const Rect.fromLTWH(18, 64, 356, 48));
      }
    }
    expect(find.byType(ArchiveShortcut), findsNWidgets(2));
    expect(t.getTopLeft(find.text('就诊摘要')).dy, t.getTopLeft(find.text('用药记录')).dy);
    await t.tap(find.text('就诊摘要'));
    await t.pumpAndSettle();
    expect(find.byType(DoctorReviewScreen), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(320, 860);
    await page(const ProfileScreen(), narrow: true);
    expect(find.text('应用锁未开启'), findsOneWidget);
    expect(find.text('手环与数据源'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('导航指示器对齐首尾标签，保留相同内边距', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    int index = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(Brightness.light),
        home: StatefulBuilder(
          builder: (context, update) => Scaffold(
            bottomNavigationBar: SplitMorphBottomDock(
              isHomeMode: false,
              selectedTabIndex: index,
              onToggleHome: () {},
              onSelectTab: (i) => update(() => index = i),
              destinations: const [
                (Icons.today_outlined, Icons.today_rounded, '今日'),
                (Icons.water_drop_outlined, Icons.water_drop_rounded, '生活'),
                (Icons.monitor_heart_outlined, Icons.monitor_heart_rounded, '体征'),
                (Icons.folder_outlined, Icons.folder_rounded, '档案'),
              ],
              composer: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final tabs = t.getRect(find.byKey(const ValueKey('dock_tabs')));
    final indicator = find.byKey(const ValueKey('dock_indicator'));
    final first = t.getRect(indicator);
    expect(first.left - tabs.left, 6);
    expect(tabs.right, 360 - 18);
    await t.tap(find.text('档案'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));
    expect(t.getRect(indicator).left, greaterThan(first.left));
    expect(t.getRect(indicator).right, lessThan(tabs.right - 6));
    await t.tap(find.text('生活'));
    await t.pumpAndSettle();
    expect(t.getRect(indicator).center.dx, closeTo(t.getCenter(find.text('生活')).dx, .01));
    await t.tap(find.text('档案'));
    await t.pumpAndSettle();
    final last = t.getRect(indicator);
    expect(tabs.right - last.right, 6);
    expect(last.top - tabs.top, 5);
    expect(tabs.bottom - last.bottom, 5);
    expect(last.center.dx, closeTo(t.getCenter(find.text('档案')).dx, 0.01));
    expect(last.size, first.size);
  });
}
