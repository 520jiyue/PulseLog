import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import 'follow_ups/follow_up_repository.dart';
import 'medications/medication_repository.dart';
import 'visits/visit_models.dart';

enum CareSection { health, medications, followUps }

class CarePlanScreen extends ConsumerStatefulWidget {
  const CarePlanScreen({super.key, this.initialSection = CareSection.health});
  final CareSection initialSection;

  @override
  ConsumerState<CarePlanScreen> createState() => _CarePlanScreenState();
}

class _CarePlanScreenState extends ConsumerState<CarePlanScreen> {
  late CareSection section = widget.initialSection;
  Future<void> _editHealthCard() async {
    final profile = ref.read(activeProfileStreamProvider).value;
    final repo = ref.read(profileRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return;

    final nameCtrl = TextEditingController(text: profile?.displayName ?? '我的健康档案');
    final bloodCtrl = TextEditingController(text: profile?.bloodType ?? '');
    final heightCtrl = TextEditingController(text: profile?.defaultHeightCm?.toString() ?? '');
    final allergyCtrl = TextEditingController(
      text: decodeTags(profile?.allergiesJson ?? '[]').join('、'),
    );
    final chronicCtrl = TextEditingController(
      text: decodeTags(profile?.chronicConditionsJson ?? '[]').join('、'),
    );
    final contactCtrl = TextEditingController(text: profile?.emergencyContact ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑基础健康卡'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '档案名称'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: bloodCtrl,
                decoration: const InputDecoration(labelText: '血型（如 A / B / AB / O）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: heightCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '默认身高 (cm)'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: allergyCtrl,
                decoration: const InputDecoration(labelText: '过敏史（用逗号或顿号分隔）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: chronicCtrl,
                decoration: const InputDecoration(labelText: '慢病/既往史（用逗号或顿号分隔）'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: contactCtrl,
                decoration: const InputDecoration(labelText: '紧急联系人'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('保存')),
        ],
      ),
    );
    if (saved != true) return;

    List<String> splitTags(String raw) =>
        raw.split(RegExp(r'[,，、;；]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    await repo.updateHealthCard(
      profileId: profileId,
      displayName: nameCtrl.text.trim().isEmpty ? '我的健康档案' : nameCtrl.text.trim(),
      bloodType: bloodCtrl.text.trim().isEmpty ? null : bloodCtrl.text.trim(),
      defaultHeightCm: double.tryParse(heightCtrl.text.trim()),
      allergiesJson: encodeTags(splitTags(allergyCtrl.text)),
      chronicConditionsJson: encodeTags(splitTags(chronicCtrl.text)),
      emergencyContact: contactCtrl.text.trim().isEmpty ? null : contactCtrl.text.trim(),
    );
  }

  Future<void> _addMedication() async {
    final repo = ref.read(medicationRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return;

    final nameCtrl = TextEditingController();
    final doseCtrl = TextEditingController();
    final freqCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加用药记录'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: '药品名称 *'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: doseCtrl,
              decoration: const InputDecoration(labelText: '剂量（如 1 片 / 10 mL）'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: freqCtrl,
              decoration: const InputDecoration(labelText: '频次（如 每日 2 次）'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('保存')),
        ],
      ),
    );
    if (ok != true || nameCtrl.text.trim().isEmpty) return;
    await repo.createMedication(
      profileId: profileId,
      name: nameCtrl.text,
      dosage: doseCtrl.text,
      frequency: freqCtrl.text,
      startDate: DateTime.now().toUtc(),
    );
  }

  Future<void> _addFollowUp() async {
    final repo = ref.read(followUpRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return;

    final contentCtrl = TextEditingController();
    var dueDate = DateTime.now().add(const Duration(days: 14));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('新增复查计划'),
          scrollable: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: contentCtrl,
                decoration: const InputDecoration(labelText: '复查内容 *'),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today_outlined),
                title: Text(DateFormat('yyyy-MM-dd').format(dueDate)),
                trailing: const Text('选日期'),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: dueDate,
                    firstDate: DateTime.now().subtract(const Duration(days: 30)),
                    lastDate: DateTime.now().add(const Duration(days: 730)),
                  );
                  if (picked != null) setDialogState(() => dueDate = picked);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('保存')),
          ],
        ),
      ),
    );
    if (ok != true || contentCtrl.text.trim().isEmpty) return;
    await repo.createFollowUp(
      profileId: profileId,
      dueDate: dueDate.toUtc(),
      content: contentCtrl.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(activeProfileStreamProvider).value;
    final meds = ref.watch(allMedicationsStreamProvider).value ?? const [];
    final followUps = ref.watch(allFollowUpsStreamProvider).value ?? const [];
    final allergies = decodeTags(profile?.allergiesJson ?? '[]');
    final chronic = decodeTags(profile?.chronicConditionsJson ?? '[]');

    final health = section == CareSection.health;
    final medication = section == CareSection.medications;
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('健康管理'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: health
                ? TextButton.icon(
                    onPressed: _editHealthCard,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('编辑'),
                  )
                : PulseAddButton(
                    label: medication ? '添加用药' : '新增复查',
                    onPressed: medication ? _addMedication : _addFollowUp,
                  ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
            child: PillSegmentBar<CareSection>(
              items: const [
                (CareSection.health, '健康卡'),
                (CareSection.medications, '用药'),
                (CareSection.followUps, '复查'),
              ],
              selected: section,
              onSelected: (next) => setState(() => section = next),
            ),
          ),
          Expanded(
            child: ListView(
              key: PageStorageKey(section),
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
              children: [
                if (health) ...[
                  BentoCard(
                    child: Row(
                      children: [
                        const SolidIconBadge(
                          icon: Icons.badge_rounded,
                          startColor: PulseColors.water,
                          endColor: PulseColors.waterLight,
                          size: 42,
                        ),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Text(
                            profile?.displayName ?? '我的健康档案',
                            style: TextStyle(color: ink, fontSize: 19, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  GroupedListCard(
                    dividerIndent: 16,
                    children: [
                      for (final (label, value) in [
                        ('血型', profile?.bloodType),
                        (
                          '身高',
                          profile?.defaultHeightCm == null
                              ? null
                              : '${profile!.defaultHeightCm} cm',
                        ),
                        ('过敏史', allergies.join('、')),
                        ('既往史与慢病', chronic.join('、')),
                        ('紧急联系人', profile?.emergencyContact),
                      ])
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 5,
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 7,
                                child: Text(
                                  value == null || value.trim().isEmpty ? '未填写' : value,
                                  textAlign: TextAlign.end,
                                  style: TextStyle(color: muted, fontSize: 15),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ] else if (medication) ...[
                  if (meds.isEmpty)
                    const PulseEmptyState(
                      icon: Icons.medication_rounded,
                      accentColor: PulseColors.diet,
                      title: '暂无用药记录',
                    )
                  else
                    GroupedListCard(
                      dividerIndent: 16,
                      children: [
                        for (final m in meds)
                          ListTile(
                            title: Text(m.name),
                            subtitle: Text(
                              [
                                MedicationStatus.fromCode(m.status).label,
                                m.dosage,
                                m.frequency,
                              ].where((v) => v.trim().isNotEmpty).join(' · '),
                            ),
                            trailing: m.status == MedicationStatus.active.code
                                ? TextButton(
                                    onPressed: () => ref
                                        .read(medicationRepositoryProvider)
                                        ?.updateStatus(m.id, MedicationStatus.completed),
                                    child: const Text('标为完成'),
                                  )
                                : IconButton(
                                    tooltip: '删除用药记录',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () =>
                                        ref.read(medicationRepositoryProvider)?.softDelete(m.id),
                                  ),
                          ),
                      ],
                    ),
                ] else ...[
                  if (followUps.isEmpty)
                    const PulseEmptyState(
                      icon: Icons.event_available_rounded,
                      accentColor: PulseColors.sleep,
                      title: '暂无复查计划',
                    )
                  else
                    for (final pending in [true, false])
                      if (followUps.any(
                        (item) => (item.reminderStatus == FollowUpStatus.pending.code) == pending,
                      )) ...[
                        SectionTitle(title: pending ? '待复查' : '历史计划'),
                        GroupedListCard(
                          dividerIndent: 16,
                          children: [
                            for (final item in followUps)
                              if ((item.reminderStatus == FollowUpStatus.pending.code) == pending)
                                ListTile(
                                  title: Text(item.content),
                                  subtitle: Text(
                                    [
                                      DateFormat(
                                        'yyyy年M月d日',
                                      ).format(DateTime.fromMillisecondsSinceEpoch(item.dueDate)),
                                      if (!pending)
                                        FollowUpStatus.fromCode(item.reminderStatus).label,
                                    ].join(' · '),
                                  ),
                                  trailing: pending
                                      ? TextButton(
                                          onPressed: () => ref
                                              .read(followUpRepositoryProvider)
                                              ?.updateStatus(item.id, FollowUpStatus.done),
                                          child: const Text('标为完成'),
                                        )
                                      : IconButton(
                                          tooltip: '删除复查计划',
                                          icon: const Icon(Icons.delete_outline),
                                          onPressed: () => ref
                                              .read(followUpRepositoryProvider)
                                              ?.softDelete(item.id),
                                        ),
                                ),
                          ],
                        ),
                        const SizedBox(height: 20),
                      ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
