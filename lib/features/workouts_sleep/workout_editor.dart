import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../../core/widgets/record_time.dart';
import '../agent/models/agent_models.dart';
import '../agent/services/agent_controller.dart';
import '../agent/services/ai_provider_client.dart';
import '../agent/services/workout_adjustment.dart';
import 'workout_description.dart';
import 'sleep_workout_models.dart';

String workoutHeartLabel(double? avg, double? max) =>
    [if (avg != null) '均 ${avg.round()}', if (max != null) '峰 ${max.round()}'].join(' · ');

Future<void> showWorkoutEditor(
  BuildContext context, {
  DateTime? day,
  WorkoutRecord? existing,
  WorkoutDraftAction? draft,
  Future<bool> Function(WorkoutDraftAction)? confirm,
}) => showPulseSheet<void>(
  context: context,
  builder: (_) => _WorkoutEditor(day: day, existing: existing, draft: draft, confirm: confirm),
);

Future<void> showWorkoutDetails(BuildContext context, WidgetRef ref, WorkoutRecord w) {
  final manual = w.externalId == null && w.sourceId == ref.read(manualSourceIdProvider);
  final type = WorkoutActivityType.fromCode(w.activityType);
  final hr = workoutHeartLabel(w.avgHr, w.maxHr);
  return showPulseSheet<void>(
    context: context,
    builder: (ctx) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: SolidIconBadge(
              icon: type.icon,
              startColor: PulseColors.workout,
              endColor: PulseColors.workoutLight,
            ),
            title: Text(
              type.label,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
            ),
            subtitle: Text(DateFormat('yyyy 年 M 月 d 日  HH:mm').format(workoutStartLocal(w))),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            children: [
              Chip(label: Text('${(w.durationSeconds / 60).round()} 分钟')),
              if (w.distanceMeters != null)
                Chip(label: Text('${(w.distanceMeters! / 1000).toStringAsFixed(2)} km')),
              if (w.caloriesKcal != null) Chip(label: Text('${w.caloriesKcal!.round()} kcal')),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: PulseColors.vitals.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                const Icon(Icons.favorite_rounded, color: PulseColors.vitals, size: 24),
                const SizedBox(width: 12),
                if (hr.isEmpty)
                  const Expanded(child: Text('本次没有心率数据'))
                else
                  for (final (name, value) in [('平均心率', w.avgHr), ('最高心率', w.maxHr)])
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: TextStyle(fontSize: 12, color: PulseColors.mutedOf(ctx)),
                          ),
                          Text(
                            value == null ? '—' : '${value.round()} bpm',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
          if (w.note.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 14), child: Text(w.note)),
          const SizedBox(height: 16),
          if (manual)
            FilledButton.icon(
              onPressed: () {
                Navigator.of(ctx).pop();
                showWorkoutEditor(context, existing: w);
              },
              icon: const Icon(Icons.edit_outlined),
              label: const Text('编辑 · AI 调整'),
            )
          else
            Text('同步记录由数据源更新', style: TextStyle(color: PulseColors.mutedOf(ctx), fontSize: 13)),
        ],
      ),
    ),
  );
}

class _WorkoutEditor extends ConsumerStatefulWidget {
  const _WorkoutEditor({this.day, this.draft, this.existing, this.confirm});
  final DateTime? day;
  final WorkoutRecord? existing;
  final WorkoutDraftAction? draft;
  final Future<bool> Function(WorkoutDraftAction)? confirm;
  @override
  ConsumerState<_WorkoutEditor> createState() => _WorkoutEditorState();
}

class _WorkoutEditorState extends ConsumerState<_WorkoutEditor> {
  WorkoutActivityType? type;
  final minutes = TextEditingController(),
      distance = TextEditingController(),
      calories = TextEditingController(),
      avg = TextEditingController(),
      peak = TextEditingController(),
      note = TextEditingController(),
      instruction = TextEditingController();
  bool busy = false, adjust = false, preview = false;
  bool get creating => widget.existing == null && widget.draft == null;
  bool pickedType = false;
  final _manual = <TextEditingController>{};

  void applyDescription(Map<String, Object> fields) {
    setState(() {
      if (!pickedType) type = WorkoutActivityType.codes[fields['activity_type']];
      for (final (ctrl, key) in [
        (minutes, 'duration_minutes'),
        (distance, 'distance_meters'),
        (calories, 'calories_kcal'),
        (avg, 'avg_hr'),
        (peak, 'max_hr'),
      ]) {
        if (_manual.contains(ctrl)) continue;
        final value = (fields[key] as num?)?.toDouble();
        final next = number(ctrl == distance && value != null ? value / 1000 : value);
        if (ctrl.text != next) ctrl.text = next;
      }
      preview = false;
      error = null;
    });
  }

  String? error;

  @override
  void initState() {
    super.initState();
    final draft = widget.draft;
    if (draft != null) {
      populate(draft);
      return;
    }
    final w = widget.existing;
    if (w != null) {
      populate(
        WorkoutDraftAction(
          activityType: w.activityType,
          durationMinutes: (w.durationSeconds / 60).round().clamp(1, 1440),
          distanceMeters: w.distanceMeters,
          caloriesKcal: w.caloriesKcal,
          avgHr: w.avgHr,
          maxHr: w.maxHr,
          note: w.note,
        ),
      );
    }
  }

  String number(double? n) => n == null ? '' : n.toString().replaceFirst(RegExp(r'\.0$'), '');
  void populate(WorkoutDraftAction v) {
    type = WorkoutActivityType.fromCode(v.activityType);
    minutes.text = v.durationMinutes.toString();
    distance.text = number(v.distanceMeters == null ? null : v.distanceMeters! / 1000);
    calories.text = number(v.caloriesKcal);
    avg.text = number(v.avgHr);
    peak.text = number(v.maxHr);
    note.text = v.note;
  }

  @override
  void dispose() {
    for (final c in [minutes, distance, calories, avg, peak, note, instruction]) {
      c.dispose();
    }
    super.dispose();
  }

  WorkoutDraftAction read() {
    double? val(TextEditingController c) {
      final text = c.text.trim();
      return text.isEmpty ? null : double.tryParse(text) ?? double.nan;
    }

    if (type == null) throw const AiProviderException('请描述或选择运动项目');
    if (minutes.text.trim().isEmpty) throw const AiProviderException('请补充运动时长');
    final d = val(distance);
    final draft = WorkoutDraftAction(
      activityType: type!.code,
      durationMinutes: int.tryParse(minutes.text.trim()) ?? 0,
      distanceMeters: d == null ? null : d * 1000,
      caloriesKcal: val(calories),
      avgHr: val(avg),
      maxHr: val(peak),
      note: note.text.trim(),
    );
    if (draft.error != null) throw AiProviderException(draft.error!);
    return draft;
  }

  Future<void> submit({bool ai = false}) async {
    if (busy || ref.read(maintenanceProvider)) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (ai && creating) {
        final description = note.text.trim();
        if (description.isEmpty) throw const AiProviderException('请先输入运动描述');
        final config = await ref.read(aiConfigFutureProvider.future);
        if (!mounted) return;
        final patch = await WorkoutAdjustment.extract(
          client: ref.read(aiProviderClientProvider),
          config: config,
          instruction: description,
        );
        if (!mounted) return;
        applyDescription({...WorkoutDescription.parse(description), ...patch});
        setState(() => preview = true);
        return;
      }
      final data = read();
      if (ai) {
        if (instruction.text.trim().isEmpty) throw const AiProviderException('请填写调整内容');
        final config = await ref.read(aiConfigFutureProvider.future);
        if (!mounted) return;
        final update = await WorkoutAdjustment.propose(
          client: ref.read(aiProviderClientProvider),
          config: config,
          current: data,
          instruction: instruction.text.trim(),
        );
        if (!mounted) return;
        setState(() {
          populate(update);
          preview = true;
          adjust = false;
          instruction.clear();
        });
        return;
      }
      if (widget.confirm != null) {
        if (!await widget.confirm!(data)) throw const AiProviderException('草稿已处理或已失效');
      } else {
        final w = widget.existing;
        final start = w != null
            ? DateTime.fromMillisecondsSinceEpoch(w.startAt, isUtc: true)
            : widget.day == null || isToday(widget.day!)
            ? DateTime.now().subtract(Duration(minutes: data.durationMinutes))
            : await pickRecordTime(context, widget.day, '运动开始时间');
        if (start == null || !mounted || ref.read(maintenanceProvider)) return;
        await ref
            .read(sleepWorkoutRepositoryProvider)!
            .recordWorkout(
              profileId: ref.read(activeProfileIdProvider)!,
              sourceId: ref.read(manualSourceIdProvider)!,
              activityType: type!,
              startAt: start.toUtc(),
              tzOffsetMinutes: w?.tzOffsetMinutes ?? start.timeZoneOffset.inMinutes,
              durationSeconds: w != null && (w.durationSeconds / 60).round() == data.durationMinutes
                  ? w.durationSeconds
                  : data.durationMinutes * 60,
              distanceMeters: data.distanceMeters,
              caloriesKcal: data.caloriesKcal,
              avgHr: data.avgHr,
              maxHr: data.maxHr,
              note: data.note,
              replacing: w,
            );
      }
      if (mounted) Navigator.of(context).pop();
    } on AiProviderException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = ai ? '调整失败，原内容已保留' : '保存失败，请检查记录是否已变化');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(TextEditingController ctrl, String label, {bool decimal = false}) => TextField(
    controller: ctrl,
    onChanged: creating ? (_) => _manual.add(ctrl) : null,
    keyboardType: TextInputType.numberWithOptions(decimal: decimal),
    decoration: InputDecoration(labelText: label, isDense: true),
  );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
    child: AbsorbPointer(
      absorbing: busy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.existing != null ? '编辑运动' : '记录运动',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : creating
                    ? () => submit(ai: true)
                    : () => setState(() => adjust = !adjust),
                icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                label: Text(creating ? 'AI 填入' : 'AI 调整'),
              ),
            ],
          ),
          if (creating) ...[
            TextField(
              key: const ValueKey('workout-description'),
              controller: note,
              minLines: 2,
              maxLines: 4,
              textInputAction: TextInputAction.done,
              onChanged: (v) => applyDescription(WorkoutDescription.parse(v)),
              decoration: InputDecoration(
                labelText: '运动描述',
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: '例如：爬坡 35 分钟，3 公里，平均心率 132',
                hintMaxLines: 2,
                helperText: '本机自动填写 · 点 AI 填入才发送描述',
                helperMaxLines: 2,
                fillColor: PulseColors.workout.withValues(alpha: .09),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (adjust) ...[
            TextField(
              controller: instruction,
              autofocus: true,
              decoration: InputDecoration(
                hintText: '改成爬坡 35 分钟，平均心率 132',
                helperText: '仅把调整指令发给模型，回填后请核对',
                suffixIcon: IconButton(
                  tooltip: '应用到表单',
                  onPressed: () => submit(ai: true),
                  icon: const Icon(Icons.arrow_upward_rounded),
                ),
              ),
              onSubmitted: (_) => submit(ai: true),
            ),
            const SizedBox(height: 10),
          ],
          if (busy) const LinearProgressIndicator(),
          if (preview)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                minutes.text.isEmpty ? '请补充时长' : '已回填，请核对后保存',
                style: TextStyle(
                  color: PulseColors.isDark(context)
                      ? PulseColors.workoutLight
                      : PulseColors.workoutHeroStart,
                ),
              ),
            ),
          ListTile(
            key: const ValueKey('workout-picker'),
            leading: SolidIconBadge(
              icon: type?.icon ?? Icons.fitness_center_rounded,
              startColor: PulseColors.workout,
              endColor: PulseColors.workoutLight,
            ),
            tileColor: PulseColors.workout.withValues(alpha: .08),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            title: Text(
              type?.label ?? '选择运动项目',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            trailing: const Icon(Icons.unfold_more_rounded),
            onTap: () async {
              final value = await showPulseSheet<WorkoutActivityType>(
                context: context,
                builder: (_) => WorkoutPicker(selected: type),
              );
              if (value != null && mounted) {
                setState(() {
                  type = value;
                  pickedType = true;
                });
              }
            },
          ),
          const SizedBox(height: 15),
          field(minutes, '时长（分钟）*'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: field(distance, '距离 (km)', decimal: true)),
              const SizedBox(width: 10),
              Expanded(child: field(calories, '消耗 (kcal)', decimal: true)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: field(avg, '平均心率 (bpm)')),
              const SizedBox(width: 10),
              Expanded(child: field(peak, '最高心率 (bpm)')),
            ],
          ),
          if (!creating) ...[
            const SizedBox(height: 12),
            TextField(
              controller: note,
              decoration: const InputDecoration(
                labelText: '备注',
                hintText: '坡度、负重、组数…',
                isDense: true,
              ),
            ),
          ],
          if (error != null)
            Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PulseColors.workoutHeroStart),
            onPressed: busy ? null : () => submit(),
            child: Text(
              widget.confirm != null
                  ? '保存并确认记录'
                  : widget.existing != null
                  ? '保存修改'
                  : '保存运动',
            ),
          ),
        ],
      ),
    ),
  );
}

class WorkoutPicker extends StatefulWidget {
  const WorkoutPicker({super.key, required this.selected});
  final WorkoutActivityType? selected;
  @override
  State<WorkoutPicker> createState() => _WorkoutPickerState();
}

class _WorkoutPickerState extends State<WorkoutPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final types = WorkoutActivityType.values.where(
      (e) => query.isEmpty || e.matches(query) || e.group.contains(query),
    );
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .76,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: '搜索运动，例如爬坡、练背、游泳',
              ),
              onChanged: (s) => setState(() => query = s.trim()),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: types.isEmpty
                  ? const Center(child: Text('没有匹配的运动'))
                  : ListView(
                      key: ValueKey(query),
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      children: [
                        for (final group in types.map((t) => t.group).toSet()) ...[
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: SectionTitle(title: group),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final t in types.where((t) => t.group == group))
                                ChoiceChip(
                                  showCheckmark: false,
                                  avatar: Icon(t.icon, size: 17),
                                  label: Text(t.label),
                                  selected: t == widget.selected,
                                  onSelected: (_) => Navigator.pop(context, t),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
