import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/action_motion.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import 'health_file_importer.dart';
import 'wearable_connector.dart';
import 'xiaomi/xiaomi_login_screen.dart';
import 'xiaomi/xiaomi_mi_fitness_connector.dart';
import 'xiaomi/xiaomi_sync_controller.dart';

/// 数据源与穿戴接入中心（支持真实 GPX / CSV 文件幂等导入 + 平台接入准备度检查）。
class DataSourcesScreen extends ConsumerStatefulWidget {
  const DataSourcesScreen({super.key});

  @override
  ConsumerState<DataSourcesScreen> createState() => _DataSourcesScreenState();
}

class _DataSourcesScreenState extends ConsumerState<DataSourcesScreen> {
  bool _busy = false;

  Future<void> _importHealthFile() async {
    final svc = ref.read(wearableSyncServiceProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (svc == null || profileId == null) return;

    final picked = await FilePicker.pickFile(
      dialogTitle: '选择 GPX 运动轨迹或健康 CSV 文件',
      type: FileType.any,
    );
    if (picked == null) return;

    final name = picked.name;
    final lower = name.toLowerCase();

    setState(() => _busy = true);
    try {
      final bytes = await picked.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true);

      final isGpx = lower.endsWith('.gpx') || text.contains('<trkpt');
      final batch = isGpx
          ? HealthFileImporter.parseGpx(text, fileName: name)
          : HealthFileImporter.parseHealthCsv(text);

      final providerKey = isGpx ? 'gpx_import' : 'csv_import';
      final displayName = isGpx ? 'GPX 运动轨迹导入' : 'CSV 健康指标导入';
      final sourceId = await svc.ensureDataSource(
        profileId: profileId,
        providerKey: providerKey,
        displayName: displayName,
      );
      final res = await svc.ingestBatch(
        profileId: profileId,
        sourceId: sourceId,
        providerKey: providerKey,
        batch: batch,
      );
      await svc.markFileImportSynced(sourceId);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            content: Text('导入完成：新增 ${res.totalInserted} 条，跳过重复 ${res.totalSkipped} 条'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('导入失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showConnectorSheet(ReservedConnectorSlot slot) {
    final steps = switch (slot.providerKey) {
      'health_connect' => const [
        '1. 在 Android 手机安装或开启「Health Connect（健康数据中心）」',
        '2. 在小米运动健康 / 华为运动健康 / Keep 中打开 Health Connect 授权',
        '3. 确认你的目标 Android 版本（需 minSdk ≥ 26）后即可接入原生 health 插件增量同步',
      ],
      'health_kit' => const [
        '1. 仅 iOS 真机可用，需 Apple 开发者账号签名开启 HealthKit Capability',
        '2. 接入后自动读取睡眠分期、静息心率、步数与运动记录',
      ],
      'fit_gpx_import' => const [
        '• GPX 运动轨迹：现已支持！直接点击上方「导入 GPX / CSV」即可自动计算距离、时长、平均/最大心率并按内容去重',
        '• FIT 二进制文件：后续可按需接入 fit_tool 解码佳明 / 高驰原始记录',
      ],
      _ => const [
        '1. 在手环官方 App（小米/华为/苹果）导出个人健康数据压缩包',
        '2. 告诉我你使用的具体品牌型号，我即可为你补齐该品牌 CSV/JSON 的专属字段解析器',
      ],
    };

    showPulseSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SolidIconBadge(
                  icon: slot.kind == ConnectorKind.platformApi
                      ? Icons.health_and_safety_rounded
                      : Icons.file_upload_rounded,
                  startColor: PulseColors.water,
                  endColor: PulseColors.waterLight,
                  size: 38,
                  iconSize: 20,
                  radius: 12,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    slot.displayName,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(slot.note, style: TextStyle(fontSize: 13.5, color: PulseColors.mutedOf(ctx))),
            const SizedBox(height: 14),
            BentoCard(
              color: PulseColors.sunkenOf(ctx),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in steps) ...[
                    Text(
                      s,
                      style: TextStyle(fontSize: 13, height: 1.45, color: PulseColors.inkOf(ctx)),
                    ),
                    if (s != steps.last) const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (slot.providerKey == 'fit_gpx_import')
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _importHealthFile();
                },
                icon: const Icon(Icons.upload_file_rounded, size: 18),
                label: const Text('立即导入 GPX / CSV'),
              )
            else
              FilledButton.tonal(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('知道了'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadDemo() async {
    final loader = ref.read(demoDataLoaderProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (loader == null || profileId == null) return;
    setState(() => _busy = true);
    try {
      await loader.loadDemoData(profileId);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已载入隔离示例数据（可随时一键清除）')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearDemo() async {
    final loader = ref.read(demoDataLoaderProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (loader == null || profileId == null) return;
    setState(() => _busy = true);
    try {
      await loader.clearDemoData(profileId);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已仅清除示例数据，真实记录不受影响')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openXiaomiLogin() async {
    await Navigator.of(context)
        .push<bool>(PulsePageRoute(builder: (_) => const XiaomiLoginScreen()));
  }

  Future<void> _syncXiaomiNow() async {
    try {
      final res = await ref.read(xiaomiSyncControllerProvider.notifier).syncNow(daysBack: 14);
      if (!mounted || res == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: !res.partial && res.needsReview == 0
              ? SavedMark(
                  label: res.totalInserted + res.updated == 0
                      ? '已是最新'
                      : '新增 ${res.totalInserted} · 更新 ${res.updated}',
                )
              : Text(res.partial ? '同步未完成，点击继续同步' : '还有 ${res.needsReview} 条重叠记录待核对'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(behavior: SnackBarBehavior.floating, content: Text('小米同步失败：$e')));
    }
  }

  Future<void> _disconnectXiaomi() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('断开小米运动健康？'),
        content: const Text('仅清除本地保存的小米登录凭证，已同步的历史健康记录会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('断开')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(xiaomiSyncControllerProvider.notifier).disconnect();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(behavior: SnackBarBehavior.floating, content: Text('已断开小米运动健康连接')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(dataSourcesStreamProvider).value ?? const [];
    final states = ref.watch(sourceSyncStatesStreamProvider).value ?? const [];
    final xiaomiState = ref.watch(xiaomiSyncControllerProvider);
    final stateBySource = {for (final s in states) s.sourceId: s};
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);

    final externalSources = sources.where((s) => s.providerKey != 'demo_seed').toList();

    final summary = xiaomiState.lastResult;
    final counts = summary?.coverage ?? const <String, int>{};
    final conflicts = summary?.needsReview ?? 0;
    final lastXiaomiText = xiaomiState.lastError != null
        ? '上次同步未完成，请重新同步'
        : xiaomiState.lastResult?.partial == true
        ? '还有历史数据待同步，请继续同步'
        : conflicts > 0
        ? '有 $conflicts 条睡眠或运动与已有记录重叠，已同时保留，请核对'
        : xiaomiState.lastSyncMs > 0
        ? '最近同步：${DateFormat('M月d日 HH:mm').format(DateTime.fromMillisecondsSinceEpoch(xiaomiState.lastSyncMs))}'
        : '已登录，等待首次同步';

    return Scaffold(
      appBar: AppBar(title: const Text('手环与数据源')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
        children: [
          StaggeredReveal(
            index: 0,
            child: GradientHeroCard(
              badgeIcon: Icons.watch_rounded,
              badgeLabel: xiaomiState.connected ? '已连接 · 自动同步' : '国行 · 未连接',
              startColor: PulseColors.xiaomiHeroStart,
              endColor: PulseColors.xiaomiHeroEnd,
              headline: const Text(
                '小米运动健康',
                style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
              ),
              subtitle: xiaomiState.connected ? lastXiaomiText : '同步睡眠、心率、血氧、体重和运动，以账号实际记录为准',
              bottom: xiaomiState.connected
                  ? Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: PulseColors.lightInk,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                            onPressed: xiaomiState.syncing ? null : _syncXiaomiNow,
                            icon: xiaomiState.syncing
                                ? const ActivityIcon(Activity.syncing, color: Colors.white)
                                : const Icon(Icons.sync_rounded, size: 18),
                            label: Text(
                              xiaomiState.syncing
                                  ? '正在同步'
                                  : xiaomiState.lastResult?.partial == true
                                  ? '继续同步'
                                  : '立即同步',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(color: Colors.white.withValues(alpha: 0.65)),
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                          ),
                          onPressed: xiaomiState.syncing ? null : _disconnectXiaomi,
                          child: const Text('断开', style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: PulseColors.lightInk,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                            onPressed: _openXiaomiLogin,
                            icon: const Icon(Icons.link_rounded, size: 18),
                            label: const Text(
                              '连接小米账号',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (summary != null && counts.isNotEmpty && xiaomiState.connected) ...[
            const SizedBox(height: 14),
            _SyncSnapshot(
              counts: counts,
              inserted: summary.totalInserted,
              updated: summary.updated,
              skipped: summary.totalSkipped,
            ),
          ],
          const SizedBox(height: 14),

          StaggeredReveal(
            index: 1,
            child: BentoCard(
              child: Row(
                children: [
                  const SolidIconBadge(
                    icon: Icons.upload_file_rounded,
                    startColor: PulseColors.workout,
                    endColor: PulseColors.workoutLight,
                    size: 40,
                    iconSize: 20,
                    radius: 12,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '导入 GPX / CSV 文件',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ink),
                        ),
                        Text('兼容佳明、高驰轨迹与中英文表格，自动去重', style: TextStyle(fontSize: 12, color: muted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _busy ? null : _importHealthFile,
                    style: FilledButton.styleFrom(shape: const StadiumBorder()),
                    child: const Text('选择文件'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),

          const SectionTitle(title: '已启用来源'),
          GroupedListCard(
            dividerIndent: 62,
            children: [
              if (externalSources.isEmpty)
                const RecordListTile(
                  leading: SolidIconBadge(
                    icon: Icons.edit_note_rounded,
                    startColor: PulseColors.workout,
                    endColor: PulseColors.workoutLight,
                  ),
                  title: '手动录入',
                  subtitle: '本机手动记录',
                )
              else
                for (final src in externalSources)
                  RecordListTile(
                    leading: SolidIconBadge(
                      icon: src.providerKey == 'manual'
                          ? Icons.edit_note_rounded
                          : src.providerKey.startsWith(XiaomiMiFitnessConnector.kProviderKey)
                          ? Icons.watch_rounded
                          : src.providerKey.contains('gpx')
                          ? Icons.route_rounded
                          : Icons.table_chart_rounded,
                      startColor: src.providerKey == 'manual'
                          ? PulseColors.workout
                          : src.providerKey.startsWith(XiaomiMiFitnessConnector.kProviderKey)
                          ? const Color(0xFFFF6900)
                          : PulseColors.water,
                      endColor: src.providerKey == 'manual'
                          ? PulseColors.workoutLight
                          : src.providerKey.startsWith(XiaomiMiFitnessConnector.kProviderKey)
                          ? const Color(0xFFFF9B3D)
                          : PulseColors.waterLight,
                    ),
                    title: src.displayName,
                    subtitle: switch (stateBySource[src.id]?.lastSyncAt) {
                      final int ts =>
                        '最近同步：${DateFormat('M月d日 HH:mm').format(DateTime.fromMillisecondsSinceEpoch(ts, isUtc: true).toLocal())}',
                      null => src.providerKey == 'manual' ? '本机手动记录' : '已就绪，等待同步数据',
                    },
                  ),
            ],
          ),
          const SizedBox(height: 22),

          const SectionTitle(title: '穿戴平台与导出生态'),
          GroupedListCard(
            dividerIndent: 62,
            children: [
              for (final slot in ConnectorRegistry.reservedSlots)
                InkWell(
                  onTap: () => _showConnectorSheet(slot),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    child: Row(
                      children: [
                        SolidIconBadge(
                          icon: slot.kind == ConnectorKind.platformApi
                              ? Icons.health_and_safety_rounded
                              : Icons.file_upload_rounded,
                          startColor: slot.providerKey == 'fit_gpx_import'
                              ? PulseColors.workout
                              : PulseColors.water,
                          endColor: slot.providerKey == 'fit_gpx_import'
                              ? PulseColors.workoutLight
                              : PulseColors.waterLight,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                slot.displayName,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: ink,
                                ),
                              ),
                              Text(slot.note, style: TextStyle(fontSize: 12, color: muted)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        PulseStatusBadge(
                          label: slot.providerKey == 'fit_gpx_import' ? '已支持' : '待配置',
                          color: slot.providerKey == 'fit_gpx_import' ? PulseColors.workout : null,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 22),

          const SectionTitle(title: '演示数据'),
          BentoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '小米成功同步后，示例睡眠、运动和体征不计入个人统计。',
                  style: TextStyle(fontSize: 13, color: muted, height: 1.4),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _loadDemo,
                        icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                        label: const Text('载入示例'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _clearDemo,
                        icon: const Icon(Icons.cleaning_services_rounded, size: 18),
                        label: const Text('清除示例'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncSnapshot extends StatefulWidget {
  const _SyncSnapshot({
    required this.counts,
    required this.inserted,
    required this.updated,
    required this.skipped,
  });
  final Map<String, int> counts;
  final int inserted, updated, skipped;
  @override
  State<_SyncSnapshot> createState() => _SyncSnapshotState();
}

class _SyncSnapshotState extends State<_SyncSnapshot> {
  int? focus;
  @override
  Widget build(BuildContext context) {
    final c = widget.counts, ink = PulseColors.inkOf(context), muted = PulseColors.mutedOf(context);
    final metrics = [
      (
        '睡眠',
        Icons.bedtime_rounded,
        PulseColors.sleepLight,
        'sleep',
        '${c["sleepParsed"]} 段 · 分期 ${c["stages"]} 段\n平均心率 ${c["nightHr"]} 段 · 平均血氧 ${c["nightOxygen"]} 段',
      ),
      (
        '心率',
        Icons.favorite_rounded,
        PulseColors.vitals,
        'heart',
        '日最低 ${c["parsed_daily_min_hr"]} 条 · 静息 ${c["parsed_resting_hr"]} 条',
      ),
      ('血氧', Icons.water_drop_rounded, PulseColors.water, 'oxygen', '${c["parsed_spo2"]} 条'),
      ('体重', Icons.monitor_weight_rounded, PulseColors.diet, 'weight', '${c["parsed_weight"]} 条'),
      ('运动', Icons.directions_run_rounded, PulseColors.workout, 'sport', '${c["sportParsed"]} 次'),
    ];
    final active = focus == null ? null : metrics[focus!];
    return BentoCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Text(
                  "云端记录",
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      children: [
                        for (final (key, n, icon) in [
                          ('新增', widget.inserted, Icons.add_circle_outline_rounded),
                          ('更新', widget.updated, Icons.sync_rounded),
                          ('跳过', widget.skipped, Icons.skip_next_rounded),
                        ]) ...[
                          const SizedBox(width: 10),
                          Tooltip(
                            triggerMode: TooltipTriggerMode.tap,
                            message: '$key $n 条',
                            child: Row(
                              children: [
                                Icon(icon, size: 16, color: muted),
                                const SizedBox(width: 3),
                                Text('$n', style: TextStyle(fontSize: 13, color: muted)),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final (index, m) in metrics.indexed)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: index == focus,
                    child: InkWell(
                      onTap: () => setState(() => focus = focus == index ? null : index),
                      child: AnimatedContainer(
                        duration: PulseMotion.durationOf(context, PulseMotion.fast),
                        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
                        decoration: BoxDecoration(
                          color: focus == index ? m.$3.withValues(alpha: .12) : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Icon(m.$2, color: (c[m.$4] ?? 0) > 0 ? m.$3 : muted, size: 21),
                            const SizedBox(height: 5),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: AnimatedCountText(
                                value: (c[m.$4] ?? 0).toDouble(),
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(m.$1, style: TextStyle(color: muted, fontSize: 12)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          AnimatedSize(
            duration: PulseMotion.durationOf(context, PulseMotion.normal),
            curve: Curves.easeOutCubic,
            child: active == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      (c[active.$4] ?? 0) == 0 ? '暂无${active.$1}记录' : active.$5,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: ink, height: 1.6),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
