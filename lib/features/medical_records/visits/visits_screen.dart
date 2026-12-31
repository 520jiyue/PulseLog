import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import 'visit_detail_screen.dart';
import 'visit_form_screen.dart';
import 'visit_models.dart';

/// 病历档案列表页：支持中文关键词搜索、就诊类型筛选与快捷录入。
class VisitsScreen extends ConsumerStatefulWidget {
  const VisitsScreen({super.key});

  @override
  ConsumerState<VisitsScreen> createState() => _VisitsScreenState();
}

class _VisitsScreenState extends ConsumerState<VisitsScreen> {
  late final _searchController = TextEditingController(text: ref.read(visitSearchQueryProvider));

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visitsAsync = ref.watch(filteredVisitsStreamProvider);
    final selectedType = ref.watch(visitTypeFilterProvider);
    final query = ref.watch(visitSearchQueryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('病历档案'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: PulseAddButton(
              label: '记病历',
              onPressed: () =>
                  Navigator.of(context)
                      .push(PulsePageRoute<void>(builder: (_) => const VisitFormScreen())),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: '搜索医院、科室、诊断、症状或标签...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空搜索',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _searchController.clear();
                          ref.read(visitSearchQueryProvider.notifier).setQuery('');
                        },
                      ),
              ),
              onChanged: (value) => ref.read(visitSearchQueryProvider.notifier).setQuery(value),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: const Text('全部'),
                    selected: selectedType == null,
                    onSelected: (_) => ref.read(visitTypeFilterProvider.notifier).setType(null),
                  ),
                ),
                for (final type in VisitType.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(type.label),
                      selected: selectedType == type,
                      onSelected: (selected) => ref
                          .read(visitTypeFilterProvider.notifier)
                          .setType(selected ? type : null),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: visitsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('加载病历失败：$err')),
              data: (items) {
                if (items.isEmpty) {
                  final hasFilter = query.trim().isNotEmpty || selectedType != null;
                  return Center(
                    child: SingleChildScrollView(
                      child: PulseEmptyState(
                        icon: hasFilter ? Icons.search_off_rounded : Icons.folder_rounded,
                        accentColor: PulseColors.water,
                        title: hasFilter ? '没有匹配的病历' : '暂无就诊记录',
                        actionLabel: hasFilter ? '清除筛选' : null,
                        onAction: hasFilter
                            ? () {
                                _searchController.clear();
                                ref.read(visitSearchQueryProvider.notifier).setQuery('');
                                ref.read(visitTypeFilterProvider.notifier).setType(null);
                              }
                            : null,
                      ),
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 28),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) => StaggeredReveal(
                    index: index.clamp(0, 6),
                    child: _VisitCard(
                      summary: items[index],
                      onTap: () => Navigator.of(context).push(
                        PulsePageRoute<void>(
                          builder: (_) => VisitDetailScreen(visitId: items[index].visit.id),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.summary, required this.onTap});

  final VisitSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final v = summary.visit;
    final dateText = DateFormat('yyyy年MM月dd日').format(summary.localDateTime);
    final tags = summary.tags;

    return BentoCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SolidIconBadge(
                icon: summary.type.icon,
                startColor: PulseColors.archive,
                endColor: PulseColors.archiveLight,
                size: 28,
                iconSize: 15,
                radius: 8,
              ),
              const SizedBox(width: 8),
              Text(
                summary.type.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: PulseColors.mutedOf(context),
                ),
              ),
              const Spacer(),
              Text(dateText, style: TextStyle(fontSize: 12, color: PulseColors.mutedOf(context))),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            v.hospital,
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (v.department.isNotEmpty || v.doctorName.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              [
                if (v.department.isNotEmpty) v.department,
                if (v.doctorName.isNotEmpty) '${v.doctorName} 医生',
              ].join(' · '),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
          if (v.diagnosis.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              v.diagnosis,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ] else if (v.chiefComplaint.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              v.chiefComplaint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (tags.isNotEmpty || summary.attachmentCount > 0) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final tag in tags.take(4))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      tag,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                if (summary.attachmentCount > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.attach_file, size: 14, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 2),
                      Text(
                        '${summary.attachmentCount} 份附件',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
