import 'dart:async';
import 'dart:io';

import 'package:pulse_log/core/security/privacy_overlay.dart';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/security/app_lock_service.dart';
import 'package:pulse_log/core/security/key_store.dart';
import 'package:pulse_log/core/vault/attachment_vault.dart';
import 'package:pulse_log/core/widgets/pulse_ui.dart';
import 'package:pulse_log/features/timeline/timeline_screen.dart';
import 'package:pulse_log/main.dart';

class _NoopBiometricAuth implements BiometricAuth {
  @override
  Future<bool> isSupported() async => false;

  @override
  Future<bool> authenticate({required String reason}) async => false;
}

class _SlowStore extends InMemoryKeyStore {
  final pending = Completer<String?>();
  @override
  Future<String?> read(String key) => pending.future;
}

void main() {
  testWidgets('锁配置超时和读取失败时不展示档案，重试后恢复', (tester) async {
    final store = _SlowStore();
    final lock = AppLockController(keyStore: store, auth: _NoopBiometricAuth());
    final first = lock.init().catchError((Object _) => lock.initializationFailed());
    await tester.pumpWidget(
      MaterialApp(
        home: PrivacyOverlay(lockController: lock, child: const Text('测试档案')),
      ),
    );
    expect(find.text('测试档案'), findsNothing);
    await tester.pump(const Duration(seconds: 11));
    await first;
    await tester.pump();
    expect(find.text('测试档案'), findsNothing);
    expect(find.text('无法读取应用锁，点击重试'), findsOneWidget);
    store.pending.complete('false');
    await tester.tap(find.text('无法读取应用锁，点击重试'));
    await tester.pumpAndSettle();
    expect(find.text('测试档案'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    lock.dispose();
  });

  testWidgets('高频日常首页打卡 + 档案页病历与复查模式联动', (tester) async {
    late Directory tempDir;
    late AppDatabase db;
    late AppBootstrap boot;
    final keyStore = InMemoryKeyStore();

    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('pulselog_widget_');
      db = AppDatabase(NativeDatabase.memory());
      final defaults = await ProfileRepository(db).ensureDefaults();
      final vault = AttachmentVault(Directory(p.join(tempDir.path, 'vault')));
      boot = AppBootstrap(
        database: db,
        vault: vault,
        keyStore: keyStore,
        appDataDir: tempDir,
        profileId: defaults.profileId,
        manualSourceId: defaults.manualSourceId,
        vaultEncrypted: false,
      );
    });

    final container = ProviderContainer(
      overrides: [
        keyStoreProvider.overrideWithValue(keyStore),
        biometricAuthProvider.overrideWithValue(_NoopBiometricAuth()),
        appBootstrapProvider.overrideWith((ref) async => boot),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const PulseLog()),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    Future<void> settle([int ms = 500]) async {
      await tester.pump();
      await tester.pump(Duration(milliseconds: ms));
    }

    // 初始位于「助手」AI-First 主页（单行变形底栏，无双胶囊堆叠）
    expect(find.text('助手'), findsWidgets);
    final dock = find.byType(SplitMorphBottomDock);
    final input = find.descendant(of: dock, matching: find.byType(TextField));
    final composer = tester.widget<TextField>(input).controller!;
    for (final topic in ['营养搭配', '运动训练', '康复指导', '健康管理']) {
      await tester.tap(find.text(topic));
      await settle();
      expect(composer.text, isEmpty);
    }
    const example = '我刚喝了 350 ml 温水';
    await tester.ensureVisible(find.text(example));
    await tester.tap(find.text(example));
    await settle();
    expect(composer.text, example);
    composer.text = '昨天';
    await tester.tap(find.text(example));
    await settle();
    expect(composer.text, '昨天 $example');
    composer.clear();

    // 助手的指标应直达对应的生活分栏，切回主页后仍可再次跳转。
    for (final (name, action) in [('饮食', '记一餐'), ('睡眠', '记睡眠'), ('运动', '记运动')]) {
      await tester.tap(find.text(name).first);
      await settle(550);
      expect(find.descendant(of: find.byType(AppBar), matching: find.text(action)), findsOneWidget);
      if (name == '饮食') {
        await tester.tap(find.descendant(of: find.byType(AppBar), matching: find.text(action)));
        await settle();
        for (final value in [
          ('吃了什么 *', '鸡肉饭'),
          ('热量 (kcal，选填)', '450'),
          ('蛋白质', '23'),
          ('碳水', '50'),
          ('脂肪', '0'),
        ]) {
          await tester.enterText(find.widgetWithText(TextField, value.$1), value.$2);
        }
        await tester.ensureVisible(find.text('保存饮食'));
        await tester.tap(find.text('保存饮食'));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await settle(800);
        await settle();
        expect(find.text('23.0 g'), findsOneWidget);
        expect(find.text('0.0 g'), findsOneWidget);
      }
      if (name == '运动') {
        expect(find.text('近 7 天运动'), findsOneWidget);
        await tester.tap(find.text('今天').first);
        await settle();
        expect(find.byTooltip('查看整周'), findsOneWidget);
        await tester.tap(find.byTooltip('查看整周'));
        await settle();
      }
      await tester.tap(find.byTooltip('AI 助手'));
      await settle(550);
    }

    // 点击左下角看板按钮切入「今日」副屏并一键喝水打卡 +300 ml
    await tester.tap(find.descendant(of: dock, matching: find.byIcon(Icons.grid_view_rounded)));
    await settle(400);
    await tester.tap(find.descendant(of: dock, matching: find.text('今日')));
    await settle(400);
    // 根页面由系统处理，分区先退到上个分区，再回助手。
    await tester.tap(find.descendant(of: dock, matching: find.text('生活')));
    await settle(550);
    await tester.binding.handlePopRoute();
    await settle(550);
    expect(tester.widget<SplitMorphBottomDock>(dock).isHomeMode, isFalse);
    expect(tester.widget<SplitMorphBottomDock>(dock).selectedTabIndex, 0);
    expect(find.byType(TimelineScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(550);
    expect(tester.widget<SplitMorphBottomDock>(dock).isHomeMode, isTrue);
    expect(ModalRoute.of(tester.element(dock))!.popDisposition, RoutePopDisposition.bubble);
    await tester.tap(find.descendant(of: dock, matching: find.byIcon(Icons.grid_view_rounded)));
    await settle(550);
    final timeline = find.byType(TimelineScreen);
    expect(find.descendant(of: timeline, matching: find.text('距目标还差 2000 ml')), findsOneWidget);

    await tester.tap(find.descendant(of: timeline, matching: find.text('+300')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(1200);
    expect(find.descendant(of: timeline, matching: find.text('距目标还差 1700 ml')), findsOneWidget);

    await tester.tap(find.descendant(of: timeline, matching: find.text('记录')));
    await settle(700);
    expect(find.text('快捷记录'), findsOneWidget);
    await tester.tap(find.text('记一餐').last);
    await settle(700);
    await settle(600);
    expect(find.text('保存饮食'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(600);
    await tester.binding.handlePopRoute();
    await settle(600);
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    tester.widget<WeekDatePicker>(find.byType(WeekDatePicker)).onSelectDay(yesterday);
    await settle();
    expect(find.text('补记'), findsOneWidget);
    final add = find.descendant(of: timeline, matching: find.text('+200'));
    await tester.tap(add);
    await settle();
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await settle();
    await tester.tap(add);
    await settle();
    await tester.tap(find.text('确定'));
    await settle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      final logs = await db.select(db.waterLogs).get();
      expect(logs.length, 2);
      final item = logs.singleWhere((e) => e.amountMl == 200);
      final dt = DateTime.fromMillisecondsSinceEpoch(item.recordedAt);
      expect(DateUtils.isSameDay(dt, yesterday), isTrue);
    });
    await settle(1200);

    // 分类筛选无结果时可清除筛选，日期与已补记的数据保持不变。
    final list = find.descendant(of: timeline, matching: find.byType(ListView)).first;
    await tester.drag(list, const Offset(0, -440));
    await settle(600);
    await tester.tap(find.byTooltip('筛选记录'));
    await settle(600);
    await tester.tap(find.text('病历').last);
    await settle(700);
    await settle(450);
    final reset = find.text('清除筛选');
    expect(reset, findsOneWidget);
    await tester.drag(list, const Offset(0, -190));
    await settle(500);
    await tester.tap(reset);
    await settle(600);
    expect(find.text('分类'), findsOneWidget);
    expect(find.text('+200 ml'), findsOneWidget);
    await tester.drag(list, const Offset(0, 860));
    await settle(850);

    // 切换 4 个副屏 Tab（生活 / 体征 / 档案 / 今日）
    for (final label in ['生活', '体征', '档案', '今日']) {
      await tester.tap(find.descendant(of: dock, matching: find.text(label)));
      await settle(400);
    }

    expect(
      DateUtils.isSameDay(
        tester.widget<WeekDatePicker>(find.byType(WeekDatePicker)).selectedDay,
        yesterday,
      ),
      isTrue,
    );

    // 进入「档案」->「病历档案」新建一条低频病历
    await tester.tap(find.descendant(of: dock, matching: find.text('档案')));
    await settle(400);
    expect(find.text('病历档案'), findsOneWidget);
    await tester.tap(find.text('待复查'));
    await settle(650);
    expect(find.text('新增复查'), findsOneWidget);
    await tester.tap(find.text('健康卡'));
    await settle();
    expect(find.text('紧急联系人'), findsOneWidget);
    await tester.pageBack();
    await settle(650);
    await tester.tap(find.text('用药记录'));
    await settle(650);
    expect(find.text('添加用药'), findsOneWidget);
    await tester.pageBack();
    await settle(650);
    await tester.tap(find.text('检验报告'));
    await settle(650);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('记检验')), findsOneWidget);
    await tester.pageBack();
    await settle(650);
    await tester.tap(find.text('病历档案'));
    await settle(500);
    await tester.tap(find.text('记病历').first);
    await settle(500);

    await tester.enterText(find.widgetWithText(TextFormField, '医院名称 *'), '北京协和医院');
    await tester.enterText(find.widgetWithText(TextFormField, '诊断结论'), '常规复查良好');
    await tester.tap(find.text('保存'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(500);

    expect(find.text('北京协和医院'), findsOneWidget);

    // 卸载 Widget 树并清理数据库
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(() async {
      await db.close().timeout(const Duration(seconds: 2));
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });
  });
}
