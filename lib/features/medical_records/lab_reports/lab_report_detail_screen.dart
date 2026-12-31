import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import 'lab_report_repository.dart';

/// 检验报告详情页：突出异常标记、支持人工确认待审核 OCR 结果，并保留原始单位/参考区间。
class LabReportDetailScreen extends ConsumerWidget {
  const LabReportDetailScreen({super.key, required this.summary});

  final LabReportSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resultsAsync = ref.watch(labResultsStreamProvider(summary.report.id));
    final theme = Theme.of(context);
    final dateText = DateFormat('yyyy年MM月dd日').format(summary.localDateTime);

    return Scaffold(
      appBar: AppBar(
        title: Text(summary.report.title),
        actions: [
          IconButton(
            tooltip: '删除报告',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('删除检验报告'),
                  content: const Text('确定移出该检验报告吗？（保留软删除标记）'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('删除'),
                    ),
                  ],
                ),
              );
              if (ok != true) return;
              await ref
                  .read(labReportRepositoryProvider)
                  ?.softDeleteReport(summary.report.id);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: ListTile(
              leading: Icon(Icons.biotech_outlined, color: theme.colorScheme.primary),
              title: Text(
                summary.report.hospital.isEmpty
                    ? '未填写医院'
                    : summary.report.hospital,
              ),
              subtitle: Text('$dateText · 共 ${summary.resultCount} 项指标'),
            ),
          ),
          const SizedBox(height: 16),
          resultsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('加载检验明细失败：$e'),
            data: (items) {
              if (items.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('该报告暂未录入检验明细项。'),
                  ),
                );
              }
              return Column(
                children: [
                  for (final r in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          title: Row(
                            children: [
                              Expanded(child: Text(r.itemNameRaw)),
                              Text(
                                r.valueNum != null
                                    ? '${r.valueNum} ${r.unit}'.trim()
                                    : (r.valueText ?? '-'),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: _flagColor(
                                    theme,
                                    AbnormalFlag.fromCode(r.abnormalFlag),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  if (r.refLow != null || r.refHigh != null)
                                    Text(
                                      '参考: ${r.refLow ?? '-'} ~ ${r.refHigh ?? '-'} ${r.unit}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  Text(
                                    AbnormalFlag.fromCode(r.abnormalFlag).label,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: _flagColor(
                                        theme,
                                        AbnormalFlag.fromCode(r.abnormalFlag),
                                      ),
                                    ),
                                  ),
                                  if (r.confirmedAt == null)
                                    TextButton.icon(
                                      onPressed: () => ref
                                          .read(labReportRepositoryProvider)
                                          ?.confirmResult(r.id),
                                      icon: const Icon(
                                        Icons.check_circle_outline,
                                        size: 16,
                                      ),
                                      label: const Text('确认入库趋势'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Color _flagColor(ThemeData theme, AbnormalFlag flag) {
    return switch (flag) {
      AbnormalFlag.high || AbnormalFlag.critical => theme.colorScheme.error,
      AbnormalFlag.low => Colors.orange.shade700,
      _ => theme.colorScheme.onSurface,
    };
  }
}
