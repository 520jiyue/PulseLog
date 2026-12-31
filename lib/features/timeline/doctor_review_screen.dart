import '../vitals/blood_pressure.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../medical_records/care_plan_screen.dart';
import '../medical_records/follow_ups/follow_up_repository.dart';
import '../medical_records/medications/medication_repository.dart';
import '../medical_records/visits/visit_models.dart';
import '../vitals/vital_models.dart';

/// 看病复查模式（只读精简视图）：
/// 一屏呈现血型、过敏史、慢病、当前用药（与历史处方区分）、待复查计划、近 3 次就诊与近 90 天体征摘要。
class DoctorReviewScreen extends ConsumerWidget {
  const DoctorReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeProfileStreamProvider).value;
    final visits = ref.watch(allVisitsStreamProvider).value ?? const [];
    final meds = ref.watch(allMedicationsStreamProvider).value ?? const [];
    final followUps = ref.watch(allFollowUpsStreamProvider).value ?? const [];
    final vitals = ref.watch(allVitalsStreamProvider).value ?? const [];
    final theme = Theme.of(context);

    final allergies = decodeTags(profile?.allergiesJson ?? '[]');
    final chronic = decodeTags(profile?.chronicConditionsJson ?? '[]');

    final activeMeds = meds.where((m) => m.status == MedicationStatus.active.code).toList();
    final historicalMeds = meds.where((m) => m.status != MedicationStatus.active.code).toList();
    final pendingFollowUps = followUps
        .where((f) => f.reminderStatus == FollowUpStatus.pending.code)
        .toList();

    final cutoff90 = DateTime.now()
        .subtract(const Duration(days: 90))
        .toUtc()
        .millisecondsSinceEpoch;
    final recentVitals = vitals.where((v) => v.recordedAt >= cutoff90).toList();
    final latestWeight = recentVitals.where((v) => v.metricType == 'weight').firstOrNull;
    final latestHeight = vitals.where((v) => v.metricType == 'height').firstOrNull;
    final bp = groupBloodPressures(recentVitals).firstOrNull;
    final latestHr = recentVitals.where((v) => v.metricType == 'resting_hr').firstOrNull;

    final bmiList = computeHistoricalBmi(
      weights: [
        if (latestWeight != null)
          WeightSample(
            recordedAtMs: latestWeight.recordedAt,
            tzOffsetMinutes: latestWeight.tzOffsetMinutes,
            weightKg: latestWeight.valueNum,
          ),
      ],
      heights: [
        if (latestHeight != null)
          HeightSample(recordedAtMs: latestHeight.recordedAt, heightCm: latestHeight.valueNum),
      ],
      fallbackDefaultHeightCm: profile?.defaultHeightCm,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('就诊摘要'),
        actions: [
          TextButton.icon(
            onPressed: () =>
                Navigator.of(context)
                    .push(PulsePageRoute<void>(builder: (_) => const CarePlanScreen())),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: const Text('健康卡'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          StaggeredReveal(
            index: 0,
            child: BentoCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const SolidIconBadge(
                        icon: Icons.medical_information_rounded,
                        startColor: PulseColors.vitals,
                        endColor: PulseColors.vitalsLight,
                        size: 38,
                        iconSize: 20,
                        radius: 12,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          profile?.displayName ?? '个人健康档案',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (profile?.bloodType != null && profile!.bloodType!.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: PulseColors.vitals.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${profile.bloodType} 型血',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: PulseColors.vitals,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (allergies.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '过敏史：${allergies.join('、')}',
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 6),
                    Text('过敏史：未填写', style: TextStyle(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                  if (chronic.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in chronic)
                          Chip(label: Text(c), visualDensity: VisualDensity.compact),
                      ],
                    ),
                  ],
                  if (profile?.emergencyContact != null &&
                      profile!.emergencyContact!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('紧急联系人：${profile.emergencyContact}', style: theme.textTheme.bodySmall),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          const SectionTitle(title: '近 90 天基础体征'),
          BentoCard(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 20,
              runSpacing: 12,
              children: [
                _ReviewMetric(
                  label: '体重',
                  value: latestWeight == null
                      ? '--'
                      : '${latestWeight.valueNum.toStringAsFixed(1)} kg',
                ),
                _ReviewMetric(
                  label: 'BMI',
                  value: bmiList.isEmpty ? '--' : bmiList.last.bmi.toStringAsFixed(1),
                ),
                _ReviewMetric(
                  label: '血压',
                  value: bp == null
                      ? '暂无完整记录'
                      : '${bp.systolic.round()}/${bp.diastolic.round()} mmHg · ${DateFormat("M月d日").format(DateTime.fromMillisecondsSinceEpoch(bp.recordedAtMs, isUtc: true).add(Duration(minutes: bp.tzOffsetMinutes)))}',
                ),
                _ReviewMetric(
                  label: '静息心率',
                  value: latestHr == null ? '--' : '${latestHr.valueNum.round()} bpm',
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          SectionTitle(title: '当前用药（${activeMeds.length}）'),
          activeMeds.isEmpty
              ? const PulseEmptyState(
                  icon: Icons.medication_outlined,
                  accentColor: PulseColors.diet,
                  title: '暂无当前正在使用的药物',
                  subtitle: '在「用药」中添加药名和剂量',
                )
              : GroupedListCard(
                  dividerIndent: 62,
                  children: [
                    for (final m in activeMeds)
                      RecordListTile(
                        leading: const SolidIconBadge(
                          icon: Icons.medication_rounded,
                          startColor: PulseColors.diet,
                          endColor: PulseColors.dietWarm,
                        ),
                        title: m.name,
                        subtitle: [
                          if (m.dosage.isNotEmpty) m.dosage,
                          if (m.frequency.isNotEmpty) m.frequency,
                        ].join(' · '),
                      ),
                  ],
                ),
          if (historicalMeds.isNotEmpty)
            ExpansionTile(
              title: Text('历史处方（${historicalMeds.length}）'),
              children: [
                for (final m in historicalMeds)
                  ListTile(
                    title: Text(m.name),
                    subtitle: Text(
                      '${MedicationStatus.fromCode(m.status).label} · ${m.dosage} ${m.frequency}'
                          .trim(),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 20),
          SectionTitle(title: '待复查计划（${pendingFollowUps.length}）'),
          pendingFollowUps.isEmpty
              ? const PulseEmptyState(
                  icon: Icons.event_repeat_rounded,
                  accentColor: PulseColors.water,
                  title: '暂无待复查计划',
                  subtitle: '记录复查日程，就医前一目了然',
                )
              : GroupedListCard(
                  dividerIndent: 62,
                  children: [
                    for (final f in pendingFollowUps)
                      RecordListTile(
                        leading: const SolidIconBadge(
                          icon: Icons.event_repeat_rounded,
                          startColor: PulseColors.water,
                          endColor: PulseColors.waterLight,
                        ),
                        title: f.content,
                        subtitle:
                            '计划日期：${DateFormat('yyyy-MM-dd').format(DateTime.fromMillisecondsSinceEpoch(f.dueDate, isUtc: true).toLocal())}',
                      ),
                  ],
                ),
          const SizedBox(height: 20),
          const SectionTitle(title: '近 3 次就诊记录'),
          if (visits.isEmpty)
            const PulseEmptyState(
              icon: Icons.folder_outlined,
              accentColor: PulseColors.archive,
              title: '暂无就诊记录',
              subtitle: '在「档案 → 病历档案」中整理历次就诊资料',
            )
          else
            GroupedListCard(
              dividerIndent: 62,
              children: [
                for (final v in visits.take(3))
                  RecordListTile(
                    leading: SolidIconBadge(
                      icon: v.type.icon,
                      startColor: PulseColors.archive,
                      endColor: PulseColors.archiveLight,
                    ),
                    title:
                        '${DateFormat('yyyy-MM-dd').format(v.localDateTime)} · ${v.visit.hospital}',
                    subtitle: [
                      if (v.visit.department.isNotEmpty) v.visit.department,
                      if (v.visit.diagnosis.isNotEmpty) v.visit.diagnosis,
                    ].join(' · '),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ReviewMetric extends StatelessWidget {
  const _ReviewMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
      ],
    );
  }
}
