import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_log/core/diagnostics/diagnostic_log.dart';
import 'package:pulse_log/core/diagnostics/project_updates.dart';
import 'package:pulse_log/core/theme/app_theme.dart';
import 'package:pulse_log/features/settings_backup/support_screen.dart';

const info = BuildInfo(version: '1.0.1', build: 2, sdk: 36, abi: 'x86_64');
const apk = '$releasesUrl/download/v1.10.0/PulseLog-v1.10.0-android.apk';

ProjectRelease release({String link = apk}) => ProjectRelease.parse({
  'tag_name': 'v1.10.0',
  'body': '支持日志导出',
  'assets': [
    {
      'name': 'PulseLog-v1.10.0-android.apk',
      'size': 45000000,
      'state': 'uploaded',
      'browser_download_url': link,
    },
  ],
});

class _Updates extends ProjectUpdates {
  int checks = 0;
  String? opened;
  @override
  Future<BuildInfo> buildInfo() async => info;
  @override
  Future<void> open(String url) async {
    opened = url;
  }

  @override
  Future<ProjectRelease> check() async {
    if (++checks == 1) throw const SocketException('offline');
    return release();
  }
}

void main() {
  test('按版本号比较，忽略构建数字，正式版优先于同号测试版', () {
    expect(release().newerThan('1.9.99'), isTrue);
    expect(release().newerThan('1.10.0+33'), isFalse);
    expect(release().newerThan('1.10.0-beta.2+3'), isTrue);
    expect(release().newerThan('2.0.0'), isFalse);
    expect(release().download, apk);
    expect(release(link: 'https://example.org/file.apk').download, isNull);
    expect(release(link: '$apk?next=x').download, isNull);
    for (final data in [
      {'draft': true, 'tag_name': 'v1.0.2'},
      {'prerelease': true, 'tag_name': 'v1.0.2'},
      {'tag_name': 'v2.0.0/../file'},
    ]) {
      expect(() => ProjectRelease.parse(data), throwsFormatException);
    }
  });

  test('日志轮转、进程重启和清空，不保存错误原文或额外字段', () async {
    final dir = await Directory.systemTemp.createTemp('pulse-diagnostics-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/${DiagnosticLog.fileName}');
    final log = DiagnosticLog();
    await log.attach(dir);
    const raw = 'secret-api-key /home/test 医疗记录 反馈测试';
    for (var i = 0; i < 230; i++) {
      log.record(Operation.aiChat, Outcome.failed, error: StateError(raw), status: 401, ms: i);
    }
    await log.flushed;
    final text = await file.readAsString();
    expect(text, isNot(contains(raw)));
    final data = jsonDecode(text) as List;
    expect(data.length, 200);
    expect(data.first['ms'], 30);
    data.add({'time': 42, 'op': 'aiModels', 'result': 'failed', 'fault': raw, 'path': raw});
    data.add({'time': 43, 'op': raw, 'result': 'failed'});
    await file.writeAsString(jsonEncode(data));
    final reopened = DiagnosticLog();
    await reopened.attach(dir);
    final report = info.report(reopened.snapshot());
    expect(report, contains('PulseLog v1.0.1 (+2)'));
    expect(report, contains('aiChat failed state HTTP 401 229ms'));
    expect(report, isNot(contains(raw)));
    expect(reopened.count, 200);
    reopened.record(
      Operation.framework,
      Outcome.failed,
      error: StateError(raw),
      stack: StackTrace.fromString(
        '#0 error (file:///home/secret/secret.dart:23:5)\n#1 build (package:pulse_log/features/agent/ui/agent_sheet.dart:123:7)',
      ),
    );
    expect(reopened.snapshot().split('\n').first, contains('agent_sheet.dart:123'));
    expect(reopened.snapshot(), isNot(contains('secret')));
    reopened.record(Operation.archive, Outcome.ok);
    await reopened.clear();
    expect(await file.exists(), isFalse);
    expect(reopened.count, 0);
    reopened.record(Operation.archive, Outcome.ok);
    await reopened.flushed;
    expect(await file.readAsString(), isNot(contains('aiChat')));
  });

  testWidgets('手动检查，离线后可重试，下载与反馈仅打开项目页面', (t) async {
    final service = _Updates();
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ProviderScope(
        overrides: [projectUpdatesProvider.overrideWithValue(service)],
        child: MaterialApp(
          theme: AppTheme.build(Brightness.dark),
          builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(1.3)),
            child: child!,
          ),
          home: const SupportScreen(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(service.checks, 0);
    await t.tap(find.text('检查更新'));
    await t.pumpAndSettle();
    await t.tap(find.text('重试'));
    await t.pumpAndSettle();
    expect(find.text('发现新版本 v1.10.0'), findsOneWidget);
    expect(service.opened, isNull);
    await t.tap(find.textContaining('下载 APK'));
    expect(service.opened, apk);
    await t.ensureVisible(find.text('反馈问题'));
    await t.tap(find.text('反馈问题'));
    expect(service.opened, issuesUrl);
    expect(t.takeException(), isNull);
  });

  testWidgets('保存的是预览快照，取消导出不显示成功，清除需确认', (t) async {
    final log = DiagnosticLog.instance;
    log.record(Operation.archive, Outcome.ok);
    String? exported;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          projectUpdatesProvider.overrideWithValue(_Updates()),
          logWriterProvider.overrideWithValue((s) async {
            exported = s;
            return false;
          }),
        ],
        child: const MaterialApp(home: SupportScreen()),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('导出诊断日志'));
    await t.pumpAndSettle();
    expect(find.text('导出前请确认'), findsOneWidget);
    expect(find.textContaining('明文 TXT'), findsOneWidget);
    expect(find.text('日志预览'), findsNothing);
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(exported, isNull);
    await t.tap(find.text('导出诊断日志'));
    await t.pumpAndSettle();
    await t.tap(find.text('继续预览'));
    await t.pumpAndSettle();
    expect(find.text('日志预览'), findsOneWidget);
    expect(exported, isNull);
    log.record(Operation.update, Outcome.failed);
    await t.tap(find.text('保存日志文件'));
    await t.pumpAndSettle();
    expect(exported, contains('archive ok'));
    expect(exported, isNot(contains('update failed')));
    expect(find.text('日志已保存，可附在反馈中'), findsNothing);
    await t.tap(find.text('清空日志'));
    await t.pumpAndSettle();
    await t.tap(find.text('取消'));
    await t.pumpAndSettle();
    expect(log.count, greaterThan(0));
    await t.pumpWidget(const SizedBox.shrink());
    await log.clear();
  });
}
