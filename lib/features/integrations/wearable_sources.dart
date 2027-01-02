import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../vitals/vital_models.dart';
import 'wearable_sync_service.dart';
import 'xiaomi/xiaomi_login_screen.dart';
import 'xiaomi/xiaomi_mi_fitness_connector.dart';
import 'xiaomi/xiaomi_sync_controller.dart';

/// 页面只依赖展示状态及可用操作，不接触账号或凭证。
class WearableSource {
  const WearableSource({
    required this.key,
    required this.title,
    required this.description,
    this.connectLabel = '连接账号',
    this.autoSync = true,
    required this.accent,
    required this.metrics,
    required this.login,
    required this.sync,
    required this.disconnect,
    required this.loaded,
    required this.connected,
    required this.syncing,
    required this.failed,
    required this.lastSyncMs,
    this.result,
  });
  final String key, title, description, connectLabel;
  final bool autoSync;
  final Color accent;
  final List<WearableMetric> metrics;
  final WidgetBuilder login;
  final Future<SyncResult?> Function() sync;
  final Future<void> Function() disconnect;
  final bool loaded, connected, syncing, failed;
  final int lastSyncMs;
  final SyncResult? result;
}

class WearableMetric {
  const WearableMetric(
    this.label,
    this.icon,
    this.color,
    this.details, {
    this.manual = const [],
    this.totalKeys = const [],
  });
  final String label;
  final IconData icon;
  final Color color;
  // 同步原始行数不等于已解析条目，明细按来源提供的覆盖字段读取。
  final Map<String, String> details;
  final List<VitalMetricKind> manual;
  // 默认第一项是总数（如睡眠），分项互斥时才指定求和字段。
  final List<String> totalKeys;
  int? count(Map<String, int>? coverage) {
    if (coverage == null || details.isEmpty) return null;
    if (totalKeys.isEmpty) return coverage[details.keys.first];
    final values = totalKeys.map((key) => coverage[key]).whereType<int>();
    return values.isEmpty ? null : values.reduce((a, b) => a + b);
  }
}

const xiaomiMetrics = [
  WearableMetric('睡眠', Icons.bedtime_rounded, PulseColors.sleep, {
    'sleepParsed': '睡眠记录',
    'stages': '含分期',
    'nightHr': '含心率',
    'nightOxygen': '含血氧',
  }),
  WearableMetric(
    '心率',
    Icons.favorite_rounded,
    PulseColors.vitals,
    {'parsed_resting_hr': '静息心率', 'parsed_daily_min_hr': '每日最低心率'},
    totalKeys: ['parsed_resting_hr', 'parsed_daily_min_hr'],
    manual: [VitalMetricKind.restingHr, VitalMetricKind.dailyMinHr],
  ),
  WearableMetric(
    '血氧',
    Icons.water_drop_rounded,
    PulseColors.water,
    {'parsed_spo2': '血氧记录'},
    manual: [VitalMetricKind.spo2],
  ),
  WearableMetric(
    '体重',
    Icons.monitor_weight_rounded,
    PulseColors.diet,
    {'parsed_weight': '体重记录'},
    manual: [VitalMetricKind.weight],
  ),
  WearableMetric('运动', Icons.directions_run_rounded, PulseColors.workout, {'sportParsed': '运动记录'}),
];

final wearableSourcesProvider = Provider<List<WearableSource>>((ref) {
  final mi = ref.watch(xiaomiSyncControllerProvider);
  return [
    WearableSource(
      key: XiaomiMiFitnessConnector.kProviderKey,
      title: '小米运动健康',
      description: '中国大陆 · 云端同步',
      accent: const Color(0xfff57832),
      metrics: xiaomiMetrics,
      login: (_) => const XiaomiLoginScreen(),
      sync: () => ref.read(xiaomiSyncControllerProvider.notifier).syncNow(daysBack: 14),
      disconnect: () => ref.read(xiaomiSyncControllerProvider.notifier).disconnect(),
      loaded: mi.loaded,
      connected: mi.connected,
      syncing: mi.syncing,
      failed: mi.lastError != null,
      lastSyncMs: mi.lastSyncMs,
      result: mi.lastResult,
    ),
  ];
});

typedef WearableOverview = ({String label, bool active, bool busy});

WearableOverview wearableOverview(List<WearableSource> sources) {
  final connected = sources.where((s) => s.connected);
  final busy = sources.any((s) => s.syncing);
  final error = connected.any((s) => s.failed);
  final partial = connected.any((s) => s.result?.partial == true);
  final label = switch (connected.length) {
    _ when busy => '同步中',
    _ when error => '同步异常',
    _ when partial => '待续传',
    0 => sources.any((s) => !s.loaded) ? '—' : '未连接',
    1 => '已连接',
    final n => '已连接 $n 个',
  };
  return (label: label, active: connected.isNotEmpty && !error && !partial, busy: busy);
}
