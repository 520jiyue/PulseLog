import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/backup/backup_service.dart';
import '../../core/backup/data_exporter.dart';
import '../../core/providers/app_providers.dart';
import '../../core/security/data_wiper.dart';
import '../../core/security/key_store.dart';
import '../../core/security/screen_security.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../agent/services/agent_controller.dart';
import '../agent/ui/ai_settings_screen.dart';
import '../integrations/data_sources_screen.dart';
import '../integrations/wearable_sources.dart';
import '../integrations/xiaomi/xiaomi_sync_controller.dart';
import '../medical_records/care_plan_screen.dart';
import '../medical_records/follow_ups/follow_up_repository.dart';
import '../vitals/vitals_screen.dart';
import '../medical_records/visits/visits_screen.dart';
import '../timeline/doctor_review_screen.dart';
import '../../core/diagnostics/diagnostic_log.dart';
import '../../core/diagnostics/project_updates.dart';
import 'support_screen.dart';
import 'archive_maintenance.dart';
import 'archive_shortcut.dart';
import '../medical_records/medications/medication_repository.dart';
import '../../core/widgets/scene_art.dart';

/// 档案页（Tab 4）：极简一屏总览，把低频备份/安全/导出收进二级子页。
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeProfileStreamProvider).value;
    final aiConfig = ref.watch(aiConfigFutureProvider);
    final aiReady = aiConfig.value?.isConfigured == true && !aiConfig.hasError;
    final lock = ref.watch(appLockControllerProvider);
    final wearables = ref.watch(wearableSourcesProvider.select(wearableOverview));
    final ink = PulseColors.inkOf(context);

    final history = ref.watch(allVisitsStreamProvider).value;
    final visits = history?.length;
    final lastVisit = history?.firstOrNull?.localDateTime;
    final activeMeds = ref.watch(
      allMedicationsStreamProvider.select(
        (data) => data.value?.where((m) => m.status == MedicationStatus.active.code).length,
      ),
    );
    final labs = ref.watch(allLabReportsStreamProvider.select((data) => data.value?.length));
    final pending = ref
        .watch(allFollowUpsStreamProvider)
        .value
        ?.where((r) => r.reminderStatus == FollowUpStatus.pending.code)
        .length;
    final dark = PulseColors.isDark(context);
    void open(Widget screen) =>
        Navigator.of(context).push(PulsePageRoute<void>(builder: (_) => screen));

    return Scaffold(
      appBar: pulseTabAppBar(context, title: const Text('档案')),
      body: ListView(
        scrollCacheExtent: const ScrollCacheExtent.pixels(56),
        padding: const EdgeInsets.fromLTRB(
          PulseLayout.gutter,
          4,
          PulseLayout.gutter,
          PulseLayout.dockScrollReserve,
        ),
        children: [
          SceneArt(
            Scene.archive,
            child: Material(
              color: Colors.transparent,
              child: Column(
                children: [
                  InkWell(
                    onTap: () =>
                        Navigator.of(context)
                            .push(PulsePageRoute<void>(builder: (_) => const CarePlanScreen())),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 12, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  profile?.displayName ?? '我的健康档案',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: ink,
                                  ),
                                ),
                                const SizedBox(height: 7),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '查看健康卡',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                          color: dark ? PulseColors.darkInk : PulseColors.waterDeep,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: dark ? PulseColors.darkInk : PulseColors.waterDeep,
                                      size: 18,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0.0, end: 1.0),
                            duration: PulseMotion.durationOf(
                              context,
                              const Duration(milliseconds: 700),
                            ),
                            curve: Curves.easeOutBack,
                            builder: (_, t, child) => Transform.translate(
                              offset: Offset(0, 12 * (1 - t)),
                              child: Transform.rotate(angle: -.16 * (1 - t), child: child),
                            ),
                            child: Image.asset(
                              'assets/health_folder.png',
                              width: 108,
                              height: 108,
                              cacheWidth: 350,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Divider(height: 1, indent: 18, endIndent: 18, color: ink.withValues(alpha: .1)),
                  Row(
                    children: [
                      for (final (count, label, route) in [
                        (visits, '病历档案', const VisitsScreen()),
                        (labs, '检验报告', const VitalsScreen(initialSection: 1)),
                        (
                          pending,
                          '待复查',
                          const CarePlanScreen(initialSection: CareSection.followUps),
                        ),
                      ])
                        Expanded(
                          child: InkWell(
                            onTap: () =>
                                Navigator.of(context)
                                    .push(PulsePageRoute<void>(builder: (_) => route)),
                            borderRadius: BorderRadius.circular(18),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                              child: Column(
                                children: [
                                  Text(
                                    count?.toString() ?? '—',
                                    style: TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                      color: ink,
                                    ),
                                  ),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      label,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: dark ? PulseColors.darkMuted : PulseColors.archive,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ArchiveShortcut(
                  action: ArchiveAction.review,
                  caption: history == null
                      ? '—'
                      : lastVisit == null
                      ? '暂无就诊'
                      : '最近 ${DateFormat(lastVisit.year == DateTime.now().year ? 'M/d' : 'yy/M/d').format(lastVisit)}',
                  onTap: () => open(const DoctorReviewScreen()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ArchiveShortcut(
                  action: ArchiveAction.medicines,
                  caption: activeMeds == null
                      ? '—'
                      : activeMeds == 0
                      ? '暂无用药'
                      : '在用 $activeMeds 项',
                  onTap: () => open(const CarePlanScreen(initialSection: CareSection.medications)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          const SectionTitle(title: '设置与数据'),
          GroupedListCard(
            dividerIndent: 62,
            children: [
              _ArchiveLink(
                icon: Icons.auto_awesome_rounded,
                accent: PulseColors.sleep,
                title: 'AI 助手',
                status: aiConfig.hasError
                    ? '读取失败'
                    : aiConfig.isLoading
                    ? '—'
                    : aiReady
                    ? '已配置'
                    : '未配置',
                active: aiReady,
                onTap: () => open(const AiSettingsScreen()),
              ),
              _ArchiveLink(
                icon: Icons.watch_rounded,
                accent: PulseColors.xiaomiHeroEnd,
                title: '手环与数据源',
                status: wearables.label,
                active: wearables.active,
                busy: wearables.busy,
                onTap: () => open(const DataSourcesScreen()),
              ),
              ListenableBuilder(
                listenable: lock,
                builder: (_, _) => _ArchiveLink(
                  icon: Icons.shield_rounded,
                  accent: PulseColors.workout,
                  title: '备份与安全',
                  status: lock.failed
                      ? '读取失败'
                      : !lock.initialized
                      ? '—'
                      : lock.enabled
                      ? '应用锁已开启'
                      : '应用锁未开启',
                  active: lock.initialized && lock.enabled && !lock.failed,
                  onTap: () => open(const BackupSecurityScreen()),
                ),
              ),
              _ArchiveLink(
                icon: Icons.system_update_rounded,
                accent: PulseColors.waterDeep,
                title: '更新与反馈',
                status: ref
                    .watch(buildInfoProvider)
                    .maybeWhen(data: (info) => 'v${info.version}', orElse: () => '诊断日志'),
                active: false,
                onTap: () => open(const SupportScreen()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ArchiveLink extends StatelessWidget {
  const _ArchiveLink({
    required this.icon,
    required this.accent,
    required this.title,
    required this.status,
    required this.active,
    this.busy = false,
    required this.onTap,
  });
  final IconData icon;
  final Color accent;
  final String title;
  final String status;
  final bool active;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = PulseColors.isDark(context);
    final muted = PulseColors.mutedOf(context);
    final color = dark ? Color.lerp(accent, Colors.white, .34)! : accent;
    final label = Text(
      title,
      style: TextStyle(
        fontSize: 15,
        color: PulseColors.inkOf(context),
        fontWeight: FontWeight.w600,
      ),
    );
    final state = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy && !MediaQuery.disableAnimationsOf(context))
          const SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 1.7))
        else if (active || busy)
          Icon(
            busy ? Icons.sync_rounded : Icons.circle,
            size: busy ? 14 : 7,
            color: busy ? PulseColors.water : PulseColors.workout,
          ),
        if (active || busy) const SizedBox(width: 6),
        Text(status, style: TextStyle(fontSize: 13, color: muted)),
      ],
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 13, 12, 13),
        child: Row(
          children: [
            Container(
              width: 35,
              height: 35,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: dark ? .18 : .11),
              ),
              child: Icon(icon, size: 19, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  if (box.maxWidth < MediaQuery.textScalerOf(context).scale(196)) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, state],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: label),
                      state,
                    ],
                  );
                },
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: PulseColors.subtleOf(context), size: 19),
          ],
        ),
      ),
    );
  }
}

/// 二级页：完整收纳加密备份、明文导出、隐私开关、云同步占位与清除数据。
class BackupSecurityScreen extends ConsumerStatefulWidget {
  const BackupSecurityScreen({super.key});

  @override
  ConsumerState<BackupSecurityScreen> createState() => _BackupSecurityScreenState();
}

class _BackupSecurityScreenState extends ConsumerState<BackupSecurityScreen> {
  static const _secureScreenKey = 'pulselog_secure_screen_v1';
  bool _secureScreen = true;
  bool _busy = false;
  final _backupService = BackupService();

  @override
  void initState() {
    super.initState();
    _loadSecureScreenPref();
  }

  Future<void> _loadSecureScreenPref() async {
    final raw = await ref.read(keyStoreProvider).read(_secureScreenKey);
    if (!mounted || raw == null) return;
    setState(() => _secureScreen = raw != 'false');
  }

  Future<String?> _askPassphrase({required String title, bool confirm = false}) {
    final p1 = TextEditingController();
    final p2 = TextEditingController();
    return showPulseSheet<String>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            TextField(
              controller: p1,
              obscureText: true,
              decoration: const InputDecoration(labelText: '备份口令（至少 8 位）'),
            ),
            if (confirm) ...[
              const SizedBox(height: 10),
              TextField(
                controller: p2,
                obscureText: true,
                decoration: const InputDecoration(labelText: '再次输入口令'),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () {
                final v1 = p1.text;
                if (v1.trim().length < 8) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(const SnackBar(content: Text('口令长度至少 8 位')));
                  return;
                }
                if (confirm && v1 != p2.text) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(const SnackBar(content: Text('两次输入口令不一致')));
                  return;
                }
                Navigator.of(ctx).pop(v1);
              },
              child: const Text('继续'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportEncryptedBackup() async {
    final boot = ref.read(appBootstrapProvider).value;
    if (boot == null) return;
    final pass = await _askPassphrase(title: '导出加密备份', confirm: true);
    if (pass == null) return;

    setState(() => _busy = true);
    try {
      final bytes = await _backupService.exportEncrypted(
        db: boot.database,
        vault: boot.vault,
        passphrase: pass,
      );
      final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final saved = await FilePicker.saveFile(
        dialogTitle: '保存 PulseLog 加密备份',
        fileName: 'pulselog_backup_$stamp.pulselog',
        bytes: bytes,
      );
      DiagnosticLog.instance.record(
        Operation.backup,
        saved == null ? Outcome.cancelled : Outcome.ok,
      );
      if (mounted && saved != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加密备份已保存（${(bytes.length / 1024).toStringAsFixed(1)} KB）')),
        );
      }
    } catch (e) {
      DiagnosticLog.instance.record(Operation.backup, Outcome.failed, error: e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出备份失败：${e is BackupException ? e.message : '请检查存储和附件'}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _checkIdle() {
    if (ref.read(xiaomiSyncControllerProvider).syncing ||
        ref.read(agentControllerProvider).sending) {
      throw const BackupException('请等待同步或 AI 回复完成后重试');
    }
  }

  Future<void> _reloadArchive() async {
    if (!mounted) return;
    try {
      ref.invalidate(agentControllerProvider);
      ref.invalidate(xiaomiSyncControllerProvider);
      ref.invalidate(appBootstrapProvider);
      await ref.read(appBootstrapProvider.future);
    } finally {
      if (mounted) ref.read(maintenanceProvider.notifier).setBusy(false);
    }
  }

  Future<void> _restoreEncryptedBackup() async {
    final boot = ref.read(appBootstrapProvider).value;
    final dbFile = boot?.dbFile;
    if (boot == null || dbFile == null) return;

    final picked = await FilePicker.pickFile(dialogTitle: '选择 PulseLog 加密备份文件', type: FileType.any);
    if (picked == null) return;

    final pass = await _askPassphrase(title: '输入备份口令');
    if (pass == null) return;

    setState(() => _busy = true);
    try {
      final Uint8List envelope = await picked.readAsBytes();
      final preview = await _backupService.inspectBackup(envelope: envelope, passphrase: pass);
      if (!mounted) return;

      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认恢复备份'),
          content: Text(
            '恢复会覆盖本机档案，并在设备上保留最近一次恢复前的加密副本。请先备份新增记录。\n'
            '日常记录：${preview.dailyCount} 条\n'
            '${preview.firstDay ?? ""} — ${preview.lastDay ?? ""}\n'
            '缺失附件：${preview.missingAttachmentCount} 份\n'
            '备份时间：${DateFormat('yyyy-MM-dd HH:mm').format(preview.createdAtUtc.toLocal())}\n'
            '病历记录：${preview.visitCount} 条\n'
            '体征记录：${preview.vitalCount} 条\n'
            '检验报告：${preview.labReportCount} 份\n'
            '加密附件：${preview.attachmentCount} 份',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('确认恢复')),
          ],
        ),
      );
      if (proceed != true) return;

      if (!mounted) return;
      _checkIdle();
      final dbKey = await getOrCreate256BitKey(boot.keyStore, SecurityKeys.dbKey);
      if (!mounted) return;
      _checkIdle();
      ref.read(maintenanceProvider.notifier).setBusy(true);
      try {
        await closeArchiveDatabase(
          ProviderScope.containerOf(context, listen: false),
          boot.database,
        );
        await _backupService.restoreInto(
          targetDbKey: dbKey,
          envelope: envelope,
          passphrase: pass,
          targetDbFile: dbFile,
          targetVault: boot.vault,
        );
      } finally {
        await _reloadArchive();
      }
      DiagnosticLog.instance.record(Operation.restore, Outcome.ok);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('备份恢复完成，已重新加载档案')));
      }
    } catch (e) {
      DiagnosticLog.instance.record(Operation.restore, Outcome.failed, error: e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('恢复失败：${e is BackupException ? e.message : '请检查文件和存储空间'}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportPlaintext({required bool asCsv}) async {
    final boot = ref.read(appBootstrapProvider).value;
    if (boot == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('明文导出隐私提示'),
        content: Text('即将导出未加密的 ${asCsv ? 'CSV' : 'JSON'} 文件，请妥善保管。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('导出')),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      final exporter = DataExporter(boot.database);
      final text = asCsv
          ? await exporter.exportVitalsCsv(profileId: boot.profileId)
          : await exporter.exportJson(profileId: boot.profileId);
      final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final ext = asCsv ? 'csv' : 'json';
      await FilePicker.saveFile(
        dialogTitle: '导出明文 $ext',
        fileName: 'pulselog_export_$stamp.$ext',
        bytes: Uint8List.fromList(utf8.encode(text)),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmWipe() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('彻底清除本机数据'),
        content: const Text('将永久删除本地数据库、全部加密附件与本机密钥，无法撤销。'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PulseColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('永久清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final boot = ref.read(appBootstrapProvider).value;
    if (boot == null) return;
    try {
      _checkIdle();
      ref.read(maintenanceProvider.notifier).setBusy(true);
      try {
        await closeArchiveDatabase(
          ProviderScope.containerOf(context, listen: false),
          boot.database,
        );
        await wipeAllLocalData(appDataDir: boot.appDataDir, keyStore: boot.keyStore);
        await ScreenSecurity.setSecureScreen(true);
      } finally {
        await _reloadArchive();
      }
      if (mounted) ref.invalidate(appLockControllerProvider);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('清除未完成，请检查存储空间或等待当前操作结束')));
      }
      return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已彻底清除本机数据并重新初始化')));
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final boot = ref.watch(appBootstrapProvider).value;
    final lockController = ref.watch(appLockControllerProvider);
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);

    if (ref.watch(maintenanceProvider)) {
      return const PopScope(
        canPop: false,
        child: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('备份与安全')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
        children: [
          const SectionTitle(title: '备份与导出'),
          GroupedListCard(
            children: [
              _SettingRow(
                icon: Icons.lock_rounded,
                startColor: PulseColors.water,
                endColor: PulseColors.waterLight,
                title: '导出加密备份',
                subtitle: '口令保护归档',
                onTap: (boot != null && !_busy) ? _exportEncryptedBackup : null,
              ),
              _SettingRow(
                icon: Icons.restore_rounded,
                startColor: PulseColors.workout,
                endColor: PulseColors.workoutLight,
                title: '恢复加密备份',
                subtitle: '校验后导入',
                onTap: (boot != null && !_busy) ? _restoreEncryptedBackup : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    const SolidIconBadge(
                      icon: Icons.download_rounded,
                      startColor: PulseColors.archive,
                      endColor: PulseColors.archiveLight,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '明文导出',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: ink),
                          ),
                          Text('无加密保护', style: TextStyle(fontSize: 12, color: muted)),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: (boot == null || _busy)
                          ? null
                          : () => _exportPlaintext(asCsv: false),
                      child: const Text('JSON'),
                    ),
                    TextButton(
                      onPressed: (boot == null || _busy)
                          ? null
                          : () => _exportPlaintext(asCsv: true),
                      child: const Text('CSV'),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),

          const SectionTitle(title: '隐私与安全'),
          GroupedListCard(
            children: [
              ListenableBuilder(
                listenable: lockController,
                builder: (context, _) => SwitchListTile(
                  secondary: const SolidIconBadge(
                    icon: Icons.fingerprint_rounded,
                    startColor: PulseColors.sleep,
                    endColor: PulseColors.sleepLight,
                  ),
                  title: const Text('应用锁'),
                  subtitle: const Text('后台 15 秒后需解锁'),
                  value: lockController.enabled,
                  onChanged: (value) async {
                    final ok = await lockController.setEnabled(value);
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(const SnackBar(content: Text('当前设备不支持生物识别或验证未通过')));
                    }
                  },
                ),
              ),
              SwitchListTile(
                secondary: const SolidIconBadge(
                  icon: Icons.shield_rounded,
                  startColor: PulseColors.workout,
                  endColor: PulseColors.workoutLight,
                ),
                title: const Text('防截屏与遮盖'),
                subtitle: const Text('进入后台时隐藏内容'),
                value: _secureScreen,
                onChanged: (value) async {
                  setState(() => _secureScreen = value);
                  await ref
                      .read(keyStoreProvider)
                      .write(_secureScreenKey, value ? 'true' : 'false');
                  await ScreenSecurity.setSecureScreen(value);
                },
              ),
              _SettingRow(
                icon: Icons.enhanced_encryption_rounded,
                startColor: PulseColors.water,
                endColor: PulseColors.waterLight,
                title: '数据库与附件加密',
                subtitle: '档案和照片均在本机加密',
                badgeText: boot?.vaultEncrypted == true ? '已启用' : '测试模式',
                badgeColor: boot?.vaultEncrypted == true ? PulseColors.workout : null,
                showChevron: false,
              ),
            ],
          ),
          const SizedBox(height: 24),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: PulseColors.danger,
              side: BorderSide(color: PulseColors.danger.withValues(alpha: 0.35)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: (boot == null || _busy) ? null : _confirmWipe,
            icon: const Icon(Icons.delete_forever_rounded, size: 20),
            label: const Text('彻底清除本机数据'),
          ),
        ],
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.icon,
    required this.startColor,
    required this.endColor,
    required this.title,
    this.subtitle = '',
    this.onTap,
    this.badgeText,
    this.badgeColor,
    this.showChevron = true,
  });

  final IconData icon;
  final Color startColor;
  final Color endColor;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final String? badgeText;
  final Color? badgeColor;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SolidIconBadge(icon: icon, startColor: startColor, endColor: endColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: ink),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                ],
              ),
            ),
            if (badgeText != null) ...[
              PulseStatusBadge(label: badgeText!, color: badgeColor),
              if (showChevron) const SizedBox(width: 6),
            ],
            if (showChevron)
              Icon(Icons.chevron_right_rounded, size: 18, color: PulseColors.subtleOf(context)),
          ],
        ),
      ),
    );
  }
}
