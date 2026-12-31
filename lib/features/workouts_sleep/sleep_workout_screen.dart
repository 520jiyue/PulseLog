import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import 'sleep_workout_models.dart';

/// 睡眠与运动记录页（含周聚合、睡眠分期条、主睡眠/午睡分离）。
class SleepWorkoutScreen extends ConsumerStatefulWidget {
  const SleepWorkoutScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<SleepWorkoutScreen> createState() => _SleepWorkoutScreenState();
}

class _SleepWorkoutScreenState extends ConsumerState<SleepWorkoutScreen> {
  late int _section;

  @override
  void initState() {
    super.initState();
    _section = widget.initialTab;
  }

  Future<void> _addSleep() async {
    final repo = ref.read(sleepWorkoutRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    final sourceId = ref.read(manualSourceIdProvider);
    if (repo == null || profileId == null || sourceId == null) return;

    var sleepType = SleepType.main;
    final durationCtrl = TextEditingController(text: '450');
    final deepCtrl = TextEditingController(text: '95');
    final lightCtrl = TextEditingController(text: '260');
    final remCtrl = TextEditingController(text: '80');
    final awakeCtrl = TextEditingController(text: '15');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('记录睡眠'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SegmentedButton<SleepType>(
                  segments: const [
                    ButtonSegment(value: SleepType.main, label: Text('主睡眠')),
                    ButtonSegment(value: SleepType.nap, label: Text('午睡')),
                  ],
                  selected: {sleepType},
                  onSelectionChanged: (s) {
                    setDialogState(() {
                      sleepType = s.first;
                      durationCtrl.text =
                          sleepType == SleepType.nap ? '30' : '450';
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: durationCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '总时长（分钟）'),
                ),
                if (sleepType == SleepType.main) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: deepCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '深睡(分)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: lightCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '浅睡(分)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: remCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'REM(分)'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: awakeCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: '清醒(分)'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final minutes = int.tryParse(durationCtrl.text.trim()) ?? 0;
    if (minutes <= 0) return;
    final now = DateTime.now();
    final tz = now.timeZoneOffset.inMinutes;
    await repo.recordSleep(
      profileId: profileId,
      sourceId: sourceId,
      startAt: now.subtract(Duration(minutes: minutes)).toUtc(),
      endAt: now.toUtc(),
      startTzOffsetMinutes: tz,
      endTzOffsetMinutes: tz,
      sleepType: sleepType,
      deepMinutes:
          sleepType == SleepType.main ? (int.tryParse(deepCtrl.text) ?? 0) : 0,
      lightMinutes:
          sleepType == SleepType.main ? (int.tryParse(lightCtrl.text) ?? 0) : 0,
      remMinutes:
          sleepType == SleepType.main ? (int.tryParse(remCtrl.text) ?? 0) : 0,
      awakeMinutes:
          sleepType == SleepType.main ? (int.tryParse(awakeCtrl.text) ?? 0) : 0,
    );
  }

  Future<void> _addWorkout() async {
    final repo = ref.read(sleepWorkoutRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    final sourceId = ref.read(manualSourceIdProvider);
    if (repo == null || profileId == null || sourceId == null) return;

    var activity = WorkoutActivityType.running;
    final minCtrl = TextEditingController(text: '30');
    final distCtrl = TextEditingController();
    final calCtrl = TextEditingController();
    final hrCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('记录运动'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final a in WorkoutActivityType.values.take(6))
                      ChoiceChip(
                        label: Text(a.label),
                        selected: activity == a,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setDialogState(() => activity = a),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: minCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '时长（分钟）*'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: distCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(labelText: '距离 (km)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: calCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: '消耗 (kcal)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: hrCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '平均心率 (bpm)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: '备注'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final mins = int.tryParse(minCtrl.text.trim()) ?? 0;
    if (mins <= 0) return;
    final now = DateTime.now();
    final distKm = double.tryParse(distCtrl.text.trim());
    await repo.recordWorkout(
      profileId: profileId,
      sourceId: sourceId,
      activityType: activity,
      startAt: now.subtract(Duration(minutes: mins)).toUtc(),
      tzOffsetMinutes: now.timeZoneOffset.inMinutes,
      durationSeconds: mins * 60,
      distanceMeters: distKm == null ? null : distKm * 1000,
      caloriesKcal: double.tryParse(calCtrl.text.trim()),
      avgHr: double.tryParse(hrCtrl.text.trim()),
      note: noteCtrl.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final sleepList = ref.watch(allSleepStreamProvider).value ?? const [];
    final workouts = ref.watch(allWorkoutsStreamProvider).value ?? const [];
    final now = DateTime.now();
    final avgMainSleep = averageMainSleepMinutes(sleepList, nowLocal: now);
    final weeklyWorkouts = summarizeWorkouts(workouts, nowLocal: now);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('睡眠与运动')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.bedtime_outlined),
                  label: Text('睡眠'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.directions_run),
                  label: Text('运动'),
                ),
              ],
              selected: {_section},
              onSelectionChanged: (s) => setState(() => _section = s.first),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
              children: [
                if (_section == 0) ...[
                  Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.bedtime_outlined,
                        color: theme.colorScheme.primary,
                      ),
                      title: Text(
                        avgMainSleep == null
                            ? '暂无近 7 天主睡眠数据'
                            : '近 7 天主睡眠均值：${formatMinutesHm(avgMainSleep.round())}',
                      ),
                      subtitle: const Text('按醒来地日期归日，主睡眠与午睡分离统计'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final SleepSession s in sleepList)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    '${DateFormat('MM月dd日').format(sleepWakeLocalDate(s))} · ${SleepType.fromCode(s.sleepType).label}',
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  const Spacer(),
                                  Text(
                                    formatMinutesHm(s.totalMinutes),
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.delete_outline, size: 18),
                                    onPressed: () => ref
                                        .read(sleepWorkoutRepositoryProvider)
                                        ?.softDeleteSleep(s.id),
                                  ),
                                ],
                              ),
                              if (s.deepMinutes + s.lightMinutes + s.remMinutes >
                                  0) ...[
                                const SizedBox(height: 8),
                                _SleepStageBar(session: s),
                                const SizedBox(height: 4),
                                Text(
                                  '深睡 ${s.deepMinutes}分 · 浅睡 ${s.lightMinutes}分 · REM ${s.remMinutes}分 · 清醒 ${s.awakeMinutes}分',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ] else ...[
                  Card(
                    child: ListTile(
                      leading: Icon(
                        Icons.directions_run,
                        color: theme.colorScheme.primary,
                      ),
                      title: Text(
                        '近 7 天：${weeklyWorkouts.count} 次 · ${weeklyWorkouts.totalMinutes} 分钟',
                      ),
                      subtitle: Text(
                        '累计 ${(weeklyWorkouts.totalDistanceMeters / 1000).toStringAsFixed(1)} km · ${weeklyWorkouts.totalCaloriesKcal.round()} kcal',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final WorkoutRecord w in workouts)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          leading: Icon(
                            WorkoutActivityType.fromCode(w.activityType).icon,
                            color: theme.colorScheme.primary,
                          ),
                          title: Text(
                            '${WorkoutActivityType.fromCode(w.activityType).label} · ${(w.durationSeconds / 60).round()} 分钟',
                          ),
                          subtitle: Text(
                            [
                              DateFormat('yyyy-MM-dd HH:mm')
                                  .format(workoutStartLocal(w)),
                              if (w.distanceMeters != null)
                                '${(w.distanceMeters! / 1000).toStringAsFixed(2)} km',
                              if (w.caloriesKcal != null)
                                '${w.caloriesKcal!.round()} kcal',
                              if (w.avgHr != null) '${w.avgHr!.round()} bpm',
                            ].join(' · '),
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => ref
                                .read(sleepWorkoutRepositoryProvider)
                                ?.softDeleteWorkout(w.id),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'sleep_workout_fab',
        onPressed: _section == 0 ? _addSleep : _addWorkout,
        icon: const Icon(Icons.add),
        label: Text(_section == 0 ? '记睡眠' : '记运动'),
      ),
    );
  }
}

class _SleepStageBar extends StatelessWidget {
  const _SleepStageBar({required this.session});

  final SleepSession session;

  @override
  Widget build(BuildContext context) {
    final total = (session.deepMinutes +
            session.lightMinutes +
            session.remMinutes +
            session.awakeMinutes)
        .clamp(1, 10000);
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        height: 8,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (session.deepMinutes > 0)
              Expanded(
                flex: session.deepMinutes,
                child: const ColoredBox(color: Color(0xFF004D40)),
              ),
            if (session.lightMinutes > 0)
              Expanded(
                flex: session.lightMinutes,
                child: const ColoredBox(color: Color(0xFF26A69A)),
              ),
            if (session.remMinutes > 0)
              Expanded(
                flex: session.remMinutes,
                child: const ColoredBox(color: Color(0xFF80CBC4)),
              ),
            if (session.awakeMinutes > 0)
              Expanded(
                flex: session.awakeMinutes,
                child: Container(
                  color: Colors.amber.shade400,
                ),
              ),
            if (total == 1) const Expanded(child: SizedBox.shrink()),
          ],
        ),
      ),
    );
  }
}
