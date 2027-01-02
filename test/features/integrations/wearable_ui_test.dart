import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/database/app_database.dart';
import 'package:pulse_log/core/database/repositories/profile_repository.dart';
import 'package:pulse_log/core/providers/app_providers.dart';
import 'package:pulse_log/core/theme/app_theme.dart';
import 'package:pulse_log/features/integrations/data_sources_screen.dart';
import 'package:pulse_log/features/integrations/wearable_sources.dart';
import 'package:pulse_log/features/integrations/wearable_sync_service.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_auth_client.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_session_store.dart';
import 'package:pulse_log/features/integrations/xiaomi/xiaomi_sync_controller.dart';
import 'package:pulse_log/features/vitals/vital_models.dart';
import 'package:pulse_log/features/vitals/vitals_repository.dart';

class _Auth extends XiaomiAuthClient {
  @override
  Future<XiaomiSession> loginWithPassword({
    required String username,
    required String password,
    String? deviceId,
    String? captchaCode,
    String? captchaIck,
  }) async {
    throw const XiaomiAuthException('验证', notificationUrl: 'https://example.test');
  }

  @override
  Future<Xiaomi2faChallenge> start2fa(
    String notificationUrl, {
    String? deviceId,
    Map<String, String>? initialCookies,
  }) async {
    return const Xiaomi2faChallenge(
      context: '',
      flag: 4,
      method: 'Phone',
      hint: '尾号 88',
      cookies: {},
      deviceId: '',
      userId: '',
    );
  }
}

class _Offline extends XiaomiSyncController {
  @override
  XiaomiSyncState build() => const XiaomiSyncState(loaded: true);
}

void main() {
  test('补记统一使用手动来源与当地时间，任一项无效回滚读数与同步队列', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final defaults = await ProfileRepository(db).ensureDefaults();
    final repo = VitalsRepository(db);
    final time = DateTime(2026, 12, 30, 8, 45);
    Future<void> save(Map<VitalMetricKind, double> readings) => repo.recordManualReadings(
      profileId: defaults.profileId,
      manualSourceId: defaults.manualSourceId,
      readings: readings,
      localTime: time,
    );
    final before = (await db.select(db.syncOutbox).get()).length;
    await expectLater(
      save({VitalMetricKind.weight: 62.5, VitalMetricKind.spo2: 101}),
      throwsArgumentError,
    );
    expect(await db.select(db.vitalRecords).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), hasLength(before));
    await save({VitalMetricKind.spo2: 97, VitalMetricKind.dailyMinHr: 55});
    final rows = await db.select(db.vitalRecords).get();
    expect(rows.map((r) => r.metricType), unorderedEquals(['spo2', 'daily_min_hr']));
    expect(
      rows.every(
        (r) =>
            r.sourceId == defaults.manualSourceId &&
            r.externalId == null &&
            r.recordedAt == time.millisecondsSinceEpoch &&
            r.tzOffsetMinutes == time.timeZoneOffset.inMinutes,
      ),
      isTrue,
    );
    expect(await db.select(db.syncOutbox).get(), hasLength(before + 2));
  });

  Future<void> tap(WidgetTester t, String text) async {
    final target = find.text(text).first;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Widget app(
    WidgetTester t, {
    List<WearableSource>? catalog,
    VitalsRepository? repo,
    String? profile,
    String? source,
  }) {
    t.view.physicalSize = const Size(320, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    return ProviderScope(
      overrides: [
        xiaomiSyncControllerProvider.overrideWith(_Offline.new),
        xiaomiAuthClientProvider.overrideWithValue(_Auth()),
        dataSourcesStreamProvider.overrideWith((_) => Stream.value([])),
        sourceSyncStatesStreamProvider.overrideWith((_) => Stream.value([])),
        if (catalog != null) wearableSourcesProvider.overrideWithValue(catalog),
        vitalsRepositoryProvider.overrideWithValue(repo),
        activeProfileIdProvider.overrideWithValue(profile),
        manualSourceIdProvider.overrideWithValue(source),
      ],
      child: MaterialApp(theme: AppTheme.build(Brightness.dark), home: const DataSourcesScreen()),
    );
  }

  testWidgets('窄屏登录默认只显示账号密码，高级输入遮挡，验证不发送空码', (t) async {
    await t.pumpWidget(app(t));
    await t.pumpAndSettle();
    expect(find.text('待配置'), findsNothing);
    await tap(t, '连接账号');
    expect(find.byType(TextField), findsNWidgets(2));
    await tap(t, '登录并同步');
    expect(find.text('请输入小米账号和密码'), findsOneWidget);
    await tap(t, '使用其他方式');
    expect(t.widgetList<TextField>(find.byType(TextField)).every((f) => f.obscureText), isTrue);
    await tap(t, '返回账号登录');
    await t.enterText(find.byType(TextField).first, 'demo');
    await t.enterText(find.byType(TextField).last, 'test');
    await tap(t, '登录并同步');
    expect(find.text('手机验证'), findsOneWidget);
    await tap(t, '验证并同步');
    expect(find.text('请输入 6 位验证码'), findsOneWidget);
    await tap(t, '返回账号登录');
    expect(find.text('小米账号'), findsOneWidget);
  });

  testWidgets('补记空项与越界提示，保存后只写填写的字段', (t) async {
    final db = AppDatabase(NativeDatabase.memory());
    final defaults = (await t.runAsync(() => ProfileRepository(db).ensureDefaults()))!;
    addTearDown(() async {
      await t.runAsync(db.close);
    });
    await t.pumpWidget(
      app(
        t,
        repo: VitalsRepository(db),
        profile: defaults.profileId,
        source: defaults.manualSourceId,
      ),
    );
    await t.pumpAndSettle();
    await tap(t, '手动补记');
    await tap(t, '保存记录');
    expect(find.text('请填写至少一项'), findsOneWidget);
    final oxygen = find.byKey(const ValueKey('spo2'));
    await t.enterText(oxygen, '111');
    await tap(t, '保存记录');
    expect(find.text('不能超过 100%'), findsOneWidget);
    await t.enterText(oxygen, '98');
    await t.enterText(find.byKey(const ValueKey('weight')), '60.3');
    await tap(t, '保存记录');
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await t.pumpAndSettle();
    expect(find.text('已补记 2 项体征'), findsOneWidget);
    await t.runAsync(() async {
      final rows = await db.select(db.vitalRecords).get();
      expect({for (final r in rows) r.metricType: r.valueNum}, {'spo2': 98, 'weight': 60.3});
    });
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.text('已补记 2 项体征'), findsNothing);
  });

  testWidgets('多来源优先显示已连接，心率计数与分期明细互不混淆', (t) async {
    WearableSource fixture(String name, bool connected) => WearableSource(
      key: name,
      title: name,
      description: '测试',
      accent: Colors.blue,
      metrics: [
        ...xiaomiMetrics,
        const WearableMetric('附加', Icons.add, Colors.blue, {'other': '附加'}),
      ],
      login: (_) => const SizedBox(),
      sync: () async => null,
      disconnect: () async {},
      loaded: true,
      connected: connected,
      syncing: false,
      failed: false,
      lastSyncMs: 0,
      result: connected
          ? const SyncResult(
              sourceId: 'demo',
              providerKey: 'demo',
              partial: true,
              coverage: {
                'sleepParsed': 5,
                'stages': 4,
                'parsed_daily_min_hr': 8,
                'parsed_resting_hr': 3,
                'heart': 924,
              },
            )
          : null,
    );
    final catalog = [fixture('备用来源', false), fixture('当前来源', true)];
    await t.pumpWidget(app(t, catalog: catalog));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('当前来源')).dy, lessThan(t.getTopLeft(find.text('备用来源')).dy));
    expect(find.text('继续同步'), findsOneWidget);
    expect(wearableOverview(catalog).label, '待续传');
    expect(xiaomiMetrics[1].count(catalog.last.result!.coverage), 11);
    expect(xiaomiMetrics.first.count(catalog.last.result!.coverage), 5);
    await tap(t, '心率');
    expect(find.text('静息心率 3'), findsOneWidget);
    expect(find.text('每日最低心率 8'), findsOneWidget);
    await tap(t, '睡眠');
    expect(find.text('含分期 4'), findsOneWidget);
    expect(find.textContaining('null'), findsNothing);
  });
}
