import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/diagnostics/diagnostic_log.dart';
import '../../core/diagnostics/project_updates.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';

final logWriterProvider = Provider<Future<bool> Function(String)>(
  (_) => (text) async {
    final stamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    return await FilePicker.saveFile(
          dialogTitle: '保存诊断日志',
          fileName: 'PulseLog-log-$stamp.txt',
          bytes: Uint8List.fromList(utf8.encode(text)),
        ) !=
        null;
  },
);

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key});
  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  final _log = DiagnosticLog.instance;
  bool _checking = false, _exporting = false, _newer = false;
  ProjectRelease? _release;
  String? _error;

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _check(BuildInfo info) async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _error = null;
      _release = null;
      _newer = false;
    });
    try {
      final release = await ref.read(projectUpdatesProvider).check();
      if (!mounted) return;
      _newer = release.newerThan(info.version);
      _release = release;
    } catch (_) {
      _error = '暂时无法检查，请重试或查看所有版本';
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _open(String url) async {
    try {
      await ref.read(projectUpdatesProvider).open(url);
    } catch (e) {
      _log.record(Operation.openLink, Outcome.failed, error: e);
      _message('打开失败，请检查浏览器设置');
    }
  }

  Future<void> _clear() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空诊断日志？'),
        content: const Text('只清除应用内的日志，已导出的文件会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('清空')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    try {
      await _log.clear();
      _message('诊断日志已清空');
    } catch (_) {
      _message('清空失败，请重试');
    }
  }

  Future<void> _preview(BuildInfo? info) async {
    if (_exporting) return;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.privacy_tip_outlined),
        title: const Text('导出前请确认'),
        scrollable: true,
        content: const Text(
          '日志包含应用版本、系统信息、操作时间、请求状态和错误位置，不含健康数值、聊天内容或密钥。\n\n'
          '导出的是明文 TXT，可能透露使用时间和功能。文件只保存到你选择的位置，不会自动上传。分享前请核对内容。',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('继续预览')),
        ],
      ),
    );
    if (!mounted || proceed != true) return;
    final events = _log.snapshot();
    final text = info?.report(events) ?? 'PulseLog · 版本读取失败\n$events\n';
    final ok = await showPulseSheet<bool>(
      context: context,
      builder: (ctx) => SizedBox(
        height: MediaQuery.sizeOf(ctx).height * .76,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle(title: '日志预览'),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Scrollbar(
                    child: SingleChildScrollView(
                      child: SelectableText(
                        text,
                        style: TextStyle(
                          color: PulseColors.inkOf(ctx),
                          fontFamily: 'monospace',
                          fontSize: 12,
                          height: 1.55,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text('将保存以上内容为明文 TXT。分享前请核对。', style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, true),
                icon: const Icon(Icons.save_alt_rounded),
                label: const Text('保存日志文件'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || ok != true) return;
    setState(() => _exporting = true);
    try {
      final saved = await ref.read(logWriterProvider)(text);
      _log.record(Operation.exportLog, saved ? Outcome.ok : Outcome.cancelled);
      if (saved) _message('日志已保存，可附在反馈中');
    } catch (e) {
      _log.record(Operation.exportLog, Outcome.failed, error: e);
      _message('保存失败，请检查存储空间和目标位置');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final build = ref.watch(buildInfoProvider);
    final info = build.value;
    final release = _release;
    final theme = Theme.of(context);
    final dark = PulseColors.isDark(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: PulseColors.mutedOf(context),
      height: 1.5,
    );
    final accent = dark ? PulseColors.waterLight : PulseColors.waterDeep;
    final title = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    final status = _checking
        ? '正在检查…'
        : _error ??
              (_newer
                  ? '发现新版本 ${release!.tag}'
                  : release != null
                  ? '已是最新版本'
                  : build.hasError
                  ? '未能读取版本信息'
                  : '当前版本');
    return Scaffold(
      appBar: AppBar(title: const Text('更新与反馈')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
              children: [
                BentoCard(
                  gradient: LinearGradient(
                    colors: dark
                        ? const [Color(0xFF162845), Color(0xFF20284C)]
                        : const [Color(0xFFDAEEFF), Color(0xFFE5E8FF)],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const SolidIconBadge(
                            icon: Icons.system_update_rounded,
                            startColor: PulseColors.waterDeep,
                            endColor: PulseColors.waterLight,
                            size: 50,
                            iconSize: 28,
                            radius: 16,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  info == null ? 'PulseLog' : 'PulseLog  v${info.version}',
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    status,
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      color: dark ? PulseColors.darkInk : PulseColors.archive,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_newer && release != null) ...[
                        if (release.notes.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(
                              release.notes,
                              maxLines: 6,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        if (release.download != null)
                          FilledButton.icon(
                            onPressed: () => _open(release.download!),
                            icon: const Icon(Icons.download_rounded),
                            label: Text(
                              '下载 APK · ${(release.bytes! / 1048576).toStringAsFixed(1)} MiB',
                            ),
                          ),
                        TextButton(
                          onPressed: () => _open(release.page),
                          child: const Text('查看发布页'),
                        ),
                      ] else
                        FilledButton.icon(
                          onPressed: _checking || build.isLoading
                              ? null
                              : info == null
                              ? () => ref.invalidate(buildInfoProvider)
                              : () => _check(info),
                          style: FilledButton.styleFrom(backgroundColor: PulseColors.waterDeep),
                          icon: _checking
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.refresh_rounded),
                          label: Text(
                            build.hasError
                                ? '重新读取版本'
                                : _error != null
                                ? '重试'
                                : '检查更新',
                          ),
                        ),
                    ],
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => _open(releasesUrl),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('所有版本'),
                  ),
                ),
                const SectionTitle(title: '测试反馈'),
                ListenableBuilder(
                  listenable: _log,
                  builder: (context, _) => GroupedListCard(
                    children: [
                      ListTile(
                        leading: const SolidIconBadge(
                          icon: Icons.description_rounded,
                          startColor: PulseColors.sleep,
                          endColor: PulseColors.sleepLight,
                        ),
                        title: Text('导出诊断日志', style: title),
                        subtitle: Text(
                          _log.count == 0 ? '暂无记录' : '最近 ${_log.count} 条 · 手动导出',
                          style: muted,
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: _exporting || _log.count == 0 ? null : () => _preview(info),
                      ),
                      ListTile(
                        leading: const SolidIconBadge(
                          icon: Icons.forum_rounded,
                          startColor: PulseColors.workoutHeroStart,
                          endColor: PulseColors.workoutLight,
                        ),
                        title: Text('反馈问题', style: title),
                        subtitle: Text('打开 GitHub，手动附上日志', style: muted),
                        trailing: Icon(Icons.open_in_new_rounded, color: accent, size: 19),
                        onTap: () => _open(issuesUrl),
                      ),
                      ListTile(
                        leading: const SolidIconBadge(
                          icon: Icons.delete_outline_rounded,
                          startColor: PulseColors.archive,
                          endColor: PulseColors.archiveLight,
                        ),
                        title: Text('清空日志', style: title),
                        onTap: _log.count == 0 || _exporting ? null : _clear,
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 12, 6, 0),
                  child: Text('本机保留最近 200 条运行事件。日志不含健康数值、聊天内容或密钥，不会自动上传。', style: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
