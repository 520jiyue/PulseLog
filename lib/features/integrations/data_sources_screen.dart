import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../vitals/vital_models.dart';
import 'health_file_importer.dart';
import 'manual_readings.dart';
import 'wearable_card.dart';
import 'wearable_sources.dart';

class DataSourcesScreen extends ConsumerStatefulWidget {
  const DataSourcesScreen({super.key});

  @override
  ConsumerState<DataSourcesScreen> createState() => _DataSourcesScreenState();
}

class _DataSourcesScreenState extends ConsumerState<DataSourcesScreen> {
  bool _busy = false;
  Timer? _timer;
  String? _message;
  bool _failed = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _show(String message, {bool failed = false}) {
    if (!mounted) return;
    _timer?.cancel();
    setState(() {
      _message = message;
      _failed = failed;
    });
    _timer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _message = null);
    });
  }

  Future<void> _run(Future<void> Function() task, String error) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await task();
    } catch (_) {
      _show(error, failed: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importHealthFile() => _run(() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: '选择 GPX 运动轨迹或健康 CSV 文件',
      type: FileType.any,
    );
    if (!mounted || picked == null) return;
    final name = picked.name;
    final lower = name.toLowerCase();
    if (lower.endsWith('.fit')) {
      _show('暂不支持 FIT，请使用 GPX 或 CSV', failed: true);
      return;
    }
    final bytes = await picked.readAsBytes();
    if (!mounted) return;
    final svc = ref.read(wearableSyncServiceProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (svc == null || profileId == null) throw StateError('档案未就绪');
    final text = utf8.decode(bytes, allowMalformed: true);
    final isGpx = lower.endsWith('.gpx') || text.contains('<trkpt');
    final batch = isGpx
        ? HealthFileImporter.parseGpx(text, fileName: name)
        : HealthFileImporter.parseHealthCsv(text);
    if (batch.vitals.isEmpty && batch.workouts.isEmpty && batch.sleepSessions.isEmpty) {
      _show('没有可导入的记录，请检查文件内容', failed: true);
      return;
    }
    final providerKey = isGpx ? 'gpx_import' : 'csv_import';
    final sourceId = await svc.ensureDataSource(
      profileId: profileId,
      providerKey: providerKey,
      displayName: isGpx ? 'GPX 运动轨迹导入' : 'CSV 健康指标导入',
    );
    final res = await svc.ingestBatch(
      profileId: profileId,
      sourceId: sourceId,
      providerKey: providerKey,
      batch: batch,
    );
    await svc.markFileImportSynced(sourceId);
    _show('新增 ${res.totalInserted} · 更新 ${res.updated} · 跳过 ${res.totalSkipped}');
  }, '导入失败，请检查 GPX 或 CSV 格式');

  Future<void> _demo(bool load) => _run(() async {
    final loader = ref.read(demoDataLoaderProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (loader == null || profileId == null) throw StateError('档案未就绪');
    if (load) {
      await loader.loadDemoData(profileId);
    } else {
      await loader.clearDemoData(profileId);
    }
    _show(load ? '已载入示例数据' : '已清除示例数据');
  }, '示例数据操作失败，请重试');

  Future<void> _disconnect(WearableSource source) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('断开${source.title}？'),
        content: const Text('停止自动同步，保留已同步的历史记录。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('断开')),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    await _run(() async {
      final current = ref.read(wearableSourcesProvider).firstWhere((s) => s.key == source.key);
      if (current.syncing || ref.read(maintenanceProvider)) {
        _show('请等待当前任务结束', failed: true);
        return;
      }
      await current.disconnect();
      _show('已断开连接');
    }, '断开失败，请重试');
  }

  Future<void> _manual(Map<VitalMetricKind, Color> metrics) async {
    final n = await showPulseSheet<int>(
      context: context,
      builder: (_) => ManualReadings(metrics: metrics),
    );
    if (n != null) _show('已补记 $n 项体征');
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(wearableSourcesProvider);
    final sources = ref.watch(dataSourcesStreamProvider).value ?? const [];
    final syncs = ref.watch(sourceSyncStatesStreamProvider).value ?? const [];
    final times = {
      for (final s in syncs)
        if (s.recordType == 'all') s.sourceId: s.lastSyncAt,
    };
    final imports = sources.where(
      (s) => s.providerKey == 'csv_import' || s.providerKey == 'gpx_import',
    );
    final metrics = <VitalMetricKind, Color>{
      for (final source in catalog)
        for (final metric in source.metrics)
          for (final kind in metric.manual) kind: metric.color,
    };
    final muted = PulseColors.mutedOf(context);
    final ordered = [...catalog.where((s) => s.connected), ...catalog.where((s) => !s.connected)];
    return Scaffold(
      appBar: AppBar(title: const Text('手环与数据源', style: TextStyle(fontSize: 22))),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
              children: [
                for (final (i, source) in ordered.indexed)
                  Padding(
                    key: ValueKey(source.key),
                    padding: const EdgeInsets.only(bottom: 20),
                    child: StaggeredReveal(
                      index: i.clamp(0, 3),
                      child: WearableCard(
                        source: source,
                        onConnect: _busy
                            ? null
                            : () =>
                                  Navigator.of(context)
                                      .push<bool>(PulsePageRoute(builder: source.login)),
                        onSync: _busy
                            ? null
                            : () => _run(() async {
                                final res = await source.sync();
                                if (res == null) _show('暂时无法同步，请稍后再试', failed: true);
                              }, '同步未完成，请检查连接后重试'),
                        onDisconnect: _busy ? null : () => _disconnect(source),
                      ),
                    ),
                  ),
                const SectionTitle(title: '补充记录'),
                GroupedListCard(
                  children: [
                    if (metrics.isNotEmpty)
                      RecordListTile(
                        leading: const SolidIconBadge(
                          icon: Icons.edit_note_rounded,
                          startColor: PulseColors.vitals,
                          endColor: PulseColors.vitalsLight,
                        ),
                        title: '手动补记',
                        subtitle: '可一次填写 ${metrics.length} 项体征',
                        trailing: Icon(Icons.chevron_right_rounded, color: muted),
                        onTap: _busy ? null : () => _manual(metrics),
                      ),
                    RecordListTile(
                      leading: const SolidIconBadge(
                        icon: Icons.upload_file_rounded,
                        startColor: PulseColors.workout,
                        endColor: PulseColors.workoutLight,
                      ),
                      title: '导入文件',
                      subtitle: 'GPX 轨迹 · CSV 体征',
                      trailing: Icon(Icons.chevron_right_rounded, color: muted),
                      onTap: _busy ? null : _importHealthFile,
                    ),
                  ],
                ),
                if (imports.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  const SectionTitle(title: '文件来源'),
                  GroupedListCard(
                    children: [
                      for (final src in imports)
                        RecordListTile(
                          leading: Icon(
                            src.providerKey == 'gpx_import'
                                ? Icons.route_rounded
                                : Icons.table_chart_rounded,
                            color: PulseColors.water,
                          ),
                          title: src.displayName,
                          subtitle: switch (times[src.id]) {
                            final int ts =>
                              '最近导入 ${DateFormat('M/d HH:mm').format(DateTime.fromMillisecondsSinceEpoch(ts))}',
                            null => '暂无导入时间',
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                BentoCard(
                  padding: EdgeInsets.zero,
                  child: Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      leading: Icon(Icons.science_outlined, color: muted, size: 21),
                      title: const Text(
                        '演示数据',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      children: [
                        Text('清除示例不会影响个人记录', style: TextStyle(color: muted, fontSize: 12)),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonal(
                                onPressed: _busy ? null : () => _demo(true),
                                child: const Text('载入示例'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: _busy ? null : () => _demo(false),
                                child: const Text('清除示例'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (_busy)
              const Align(
                alignment: Alignment.topCenter,
                child: LinearProgressIndicator(minHeight: 2),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: PulseMotion.durationOf(context, PulseMotion.fast),
                  child: _message == null
                      ? null
                      : Padding(
                          key: ValueKey(_message),
                          padding: const EdgeInsets.all(18),
                          child: Semantics(
                            liveRegion: true,
                            child: BentoCard(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _failed
                                        ? Icons.info_outline_rounded
                                        : Icons.check_circle_rounded,
                                    color: _failed ? PulseColors.danger : PulseColors.workout,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(child: Text(_message!)),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
