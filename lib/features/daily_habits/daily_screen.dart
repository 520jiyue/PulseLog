import '../../core/widgets/record_time.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../agent/services/agent_controller.dart';
import '../agent/services/photo_recognition.dart';
import '../agent/ui/record_photo.dart';
import '../workouts_sleep/sleep_workout_models.dart';
import '../workouts_sleep/workout_editor.dart';
import 'sleep_panel.dart';
import 'daily_habits_repository.dart';
import 'habit_summaries.dart';
import 'week_bars.dart';
import 'water_history.dart';

/// 高频日常生活页（Tab 1）：喝水 / 饮食 / 睡眠 / 运动，使用 GroupedListCard 彻底消灭盒子堆叠。
class DailyScreen extends ConsumerStatefulWidget {
  const DailyScreen({super.key, this.recordDay, this.initialTab = 0, this.startRecording = false});

  final int initialTab;
  final bool startRecording;
  final DateTime? recordDay;

  @override
  ConsumerState<DailyScreen> createState() => DailyScreenState();
}

class DailyScreenState extends ConsumerState<DailyScreen> {
  late int _tab;
  int _pageLimit = 40;
  int _waterDays = 7;
  int _workoutLimit = 16;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    if (widget.startRecording) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) _record();
      });
    }
  }

  void _record() {
    switch (_tab) {
      case 0:
        _showCustomWaterSheet();
      case 1:
        _showAddMealSheet();
      case 2:
        _showAddSleepSheet();
      default:
        _showAddWorkoutSheet();
    }
  }

  void selectTab(int tab) {
    if (_tab != tab) setState(() => _tab = tab);
  }

  Future<bool> _quickAddWater(int amountMl, {DrinkType type = DrinkType.water}) async {
    final time = await pickRecordTime(context, widget.recordDay, '补记饮水');
    if (time == null || !mounted) return false;
    final repo = ref.read(dailyHabitsRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return false;
    await repo.recordWater(
      profileId: profileId,
      amountMl: amountMl,
      drinkType: type,
      recordedAt: time,
    );
    return true;
  }

  Future<void> _showCustomWaterSheet() async {
    final amountCtrl = TextEditingController(text: '250');
    var drinkType = DrinkType.water;
    await showPulseSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('记录饮水 / 饮品', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              PillFilterStrip<DrinkType>(
                items: [for (final t in DrinkType.values) (t, t.label)],
                selected: drinkType,
                onSelected: (v) => setSheetState(() => drinkType = v),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '容量 (ml)', suffixText: 'ml'),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () async {
                  final ml = int.tryParse(amountCtrl.text.trim()) ?? 0;
                  if (ml <= 0) return;
                  if (await _quickAddWater(ml, type: drinkType) && ctx.mounted) {
                    Navigator.of(ctx).pop();
                  }
                },
                child: const Text('记录'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editWaterGoal(int current) async {
    final ctrl = TextEditingController(text: '$current');
    await showPulseSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('设置每日喝水目标', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '目标容量 (ml)', suffixText: 'ml'),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () async {
                final val = int.tryParse(ctrl.text.trim()) ?? 0;
                if (val <= 0) return;
                Navigator.of(ctx).pop();
                await ref.read(dailyHabitsRepositoryProvider)?.setWaterGoalMl(val);
              },
              child: const Text('保存目标'),
            ),
          ],
        ),
      ),
    );
  }

  bool _saving = false;
  Future<void> _saveEntry(BuildContext ctx, Future<Object?> Function() save) async {
    if (_saving) return;
    _saving = true;
    try {
      await save();
      if (ctx.mounted) Navigator.of(ctx).pop();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('保存失败，输入已保留')));
      }
    } finally {
      _saving = false;
    }
  }

  Future<void> _showAddMealSheet({bool openCamera = false}) async {
    final repo = ref.read(dailyHabitsRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return;

    final time = await pickRecordTime(context, widget.recordDay, '用餐时间');
    if (time == null || !mounted) return;
    final hour = time.hour;
    var mealType = hour < 10
        ? MealType.breakfast
        : (hour < 15 ? MealType.lunch : (hour < 21 ? MealType.dinner : MealType.snack));
    RecordImage? photo;
    bool estimated = false;
    final summaryCtrl = TextEditingController();
    final calCtrl = TextEditingController();
    final nutrients = [
      for (final label in ['蛋白质', '碳水', '脂肪']) (label, TextEditingController()),
    ];
    String? error;
    double? amount(TextEditingController ctrl) => double.tryParse(ctrl.text.trim());
    bool invalid(TextEditingController ctrl) {
      final n = amount(ctrl);
      return ctrl.text.trim().isNotEmpty && (n == null || !n.isFinite || n < 0);
    }

    await showPulseSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('记一餐', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              RecordPhotoBar(
                openCamera: openCamera,
                onApply: (selection) {
                  final result = selection.result;
                  setSheetState(() {
                    summaryCtrl.text = result.title;
                    calCtrl.text = photoNumber(result.calories);
                    nutrients[0].$2.text = photoNumber(result.protein);
                    nutrients[1].$2.text = photoNumber(result.carbs);
                    nutrients[2].$2.text = photoNumber(result.fat);
                    photo = selection.mealImage;
                    estimated = true;
                    error = null;
                  });
                },
              ),
              if (estimated)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        photo == null ? 'AI 估算 · 请核对份量' : 'AI 估算 · 照片将加密保存',
                        style: Theme.of(ctx).textTheme.bodySmall,
                      ),
                    ),
                    if (photo != null)
                      IconButton(
                        tooltip: '不保存照片',
                        onPressed: () => setSheetState(() => photo = null),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              PillSegmentBar<MealType>(
                items: [
                  for (final t in MealType.values)
                    if (t != MealType.unknown) (t, t.label),
                ],
                selected: mealType,
                onSelected: (v) => setSheetState(() => mealType = v),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: summaryCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: '吃了什么 *', hintText: '如 鸡胸肉沙拉 + 全麦面包'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: calCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: '热量 (kcal，选填)'),
              ),
              const SizedBox(height: 14),
              const Text('营养成分（克，选填）', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              LayoutBuilder(
                builder: (context, constraints) {
                  final narrow =
                      constraints.maxWidth < 315 || MediaQuery.textScalerOf(context).scale(16) > 19;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (label, controller) in nutrients)
                        SizedBox(
                          width: narrow ? constraints.maxWidth : (constraints.maxWidth - 17) / 3,
                          child: TextField(
                            controller: controller,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: label,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 14,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(error!, style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
                ),
              const SizedBox(height: 18),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: PulseColors.dietHeroStart),
                onPressed: () async {
                  if (summaryCtrl.text.trim().isEmpty) {
                    setSheetState(() => error = '请填写吃了什么');
                    return;
                  }
                  if (invalid(calCtrl) || nutrients.any((entry) => invalid(entry.$2))) {
                    setSheetState(() => error = '热量和营养成分请填写非负数字，或留空');
                    return;
                  }

                  await _saveEntry(ctx, () async {
                    final image = photo;
                    String? blobId;
                    if (image != null) {
                      final boot = ref.read(appBootstrapProvider).requireValue;
                      final config = await ref.read(aiConfigFutureProvider.future);
                      if (!mounted || !ctx.mounted || ref.read(maintenanceProvider)) return null;
                      if (config.saveMealPhotos) {
                        blobId = await AgentController.storeEncryptedMealPhoto(
                          db: boot.database,
                          vault: boot.vault,
                          bytes: image.bytes,
                          mime: image.mime,
                        );
                      }
                    }
                    return repo.recordMeal(
                      profileId: profileId,
                      photoBlobId: blobId,
                      mealType: mealType,
                      recordedAt: time,
                      summary: summaryCtrl.text,
                      caloriesKcal: amount(calCtrl),
                      proteinG: amount(nutrients[0].$2),
                      carbsG: amount(nutrients[1].$2),
                      fatG: amount(nutrients[2].$2),
                    );
                  });
                },
                child: const Text('保存饮食'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddSleepSheet() async {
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

    await showPulseSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('记录睡眠', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              PillSegmentBar<SleepType>(
                items: const [(SleepType.main, '主睡眠'), (SleepType.nap, '午睡')],
                selected: sleepType,
                onSelected: (v) => setSheetState(() {
                  sleepType = v;
                  durationCtrl.text = v == SleepType.nap ? '30' : '450';
                }),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: durationCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '总时长（分钟）'),
              ),
              if (sleepType == SleepType.main) ...[
                const SizedBox(height: 10),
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
                const SizedBox(height: 10),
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
              const SizedBox(height: 18),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: PulseColors.sleep),
                onPressed: () async {
                  final mins = int.tryParse(durationCtrl.text.trim()) ?? 0;
                  if (mins <= 0) return;

                  final now = await pickRecordTime(ctx, widget.recordDay, '醒来时间');
                  if (now == null || !ctx.mounted) return;
                  final tz = now.timeZoneOffset.inMinutes;
                  await _saveEntry(
                    ctx,
                    () => repo.recordSleep(
                      profileId: profileId,
                      sourceId: sourceId,
                      startAt: now.subtract(Duration(minutes: mins)).toUtc(),
                      endAt: now.toUtc(),
                      startTzOffsetMinutes: tz,
                      endTzOffsetMinutes: tz,
                      sleepType: sleepType,
                      deepMinutes: sleepType == SleepType.main
                          ? (int.tryParse(deepCtrl.text) ?? 0)
                          : 0,
                      lightMinutes: sleepType == SleepType.main
                          ? (int.tryParse(lightCtrl.text) ?? 0)
                          : 0,
                      remMinutes: sleepType == SleepType.main
                          ? (int.tryParse(remCtrl.text) ?? 0)
                          : 0,
                      awakeMinutes: sleepType == SleepType.main
                          ? (int.tryParse(awakeCtrl.text) ?? 0)
                          : 0,
                    ),
                  );
                },
                child: const Text('保存睡眠'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showAddWorkoutSheet() => showWorkoutEditor(context, day: widget.recordDay);

  @override
  Widget build(BuildContext context) {
    final selected = localDay(widget.recordDay ?? DateTime.now());
    final todayWindow = (day: selected, limit: null);
    final window = (day: widget.recordDay, limit: _pageLimit);
    final waterLogs = _tab == 0
        ? ref
                  .watch(
                    widget.recordDay == null
                        ? waterDaysProvider(_waterDays + 1)
                        : waterWindowProvider(todayWindow),
                  )
                  .value ??
              const []
        : const <WaterLog>[];
    final waterGoal =
        (_tab == 0 ? ref.watch(waterGoalMlStreamProvider).value : null) ??
        DailyHabitsRepository.defaultWaterGoalMl;
    final mealLogs = _tab == 1
        ? ref.watch(mealWindowProvider(window)).value ?? const []
        : const <MealLog>[];
    final sleepList = _tab == 2
        ? ref.watch(allSleepStreamProvider).value ?? const []
        : const <SleepSession>[];
    final workouts = _tab == 3
        ? ref.watch(allWorkoutsStreamProvider).value ?? const []
        : const <WorkoutRecord>[];
    final now = widget.recordDay ?? DateTime.now();

    late final todayWater = sumWaterForDay(
      ref.watch(waterWindowProvider(todayWindow)).value ?? const [],
      now,
    );
    late final todayMeals = summarizeMealsForDay(
      ref.watch(mealWindowProvider(todayWindow)).value ?? const [],
      now,
    );

    late final weeklyWorkouts = summarizeWorkouts(workouts, nowLocal: now);

    late final workoutBars = workoutMinutesByDay(workouts, now);

    return Scaffold(
      appBar: pulseTabAppBar(
        context,
        title: widget.recordDay == null
            ? const Text('生活')
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  DateFormat('M月d日 · 补记').format(now),
                  style: const TextStyle(fontSize: 21),
                ),
              ),
        action: PulseAddButton(
          accent: const [
            PulseColors.waterDeep,
            Color(0xFF99420D),
            PulseColors.sleepHeroStart,
            Color(0xFF006C52),
          ][_tab],
          onPressed: _record,
          label: switch (_tab) {
            0 => '记饮品',
            1 => '记一餐',
            2 => '记睡眠',
            _ => '记运动',
          },
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: PulseLayout.tabInsets,
            child: HabitTabs(selected: _tab, onSelect: selectTab),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: PulseMotion.durationOf(context, PulseMotion.normal),
              switchInCurve: PulseMotion.smooth,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.025),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: ListView(
                key: PageStorageKey('daily_tab_$_tab'),
                scrollCacheExtent: const ScrollCacheExtent.pixels(56),
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 120),
                children: [
                  if (_tab == 0) ...[
                    WaterWaveHeroCard(
                      currentMl: todayWater,
                      goalMl: waterGoal,
                      onQuickAdd: _quickAddWater,
                      onTapGoal: () => _editWaterGoal(waterGoal),
                    ),
                    const SizedBox(height: 14),
                    WeekBars.water(
                      end: selected,
                      logs: ref.watch(waterWeekProvider(selected)).value ?? const [],
                    ),
                    const SizedBox(height: 22),

                    WaterHistory(
                      logs: waterLogs,
                      limit: _waterDays,
                      onMore: () => setState(() => _waterDays += 7),
                    ),
                  ] else if (_tab == 1) ...[
                    NutritionOverview(
                      day: selected,
                      meals: todayMeals.meals,
                      onCamera: () => _showAddMealSheet(openCamera: true),
                    ),
                    const SizedBox(height: 22),
                    if (mealLogs.isNotEmpty)
                      SectionTitle(title: widget.recordDay == null ? '最近饮食' : '当日饮食记录'),
                    if (mealLogs.isEmpty)
                      const PulseEmptyState(
                        icon: Icons.restaurant_rounded,
                        accentColor: PulseColors.diet,
                        title: '暂无饮食记录',
                      )
                    else
                      GroupedListCard(
                        dividerIndent: 62,
                        children: [
                          for (final MealLog m in mealLogs)
                            RecordListTile(
                              dismissKey: ValueKey('meal_${m.id}'),
                              leading: SolidIconBadge(
                                icon: MealType.fromCode(m.mealType).icon,
                                startColor: PulseColors.diet,
                                endColor: PulseColors.dietWarm,
                              ),
                              title: '${MealType.fromCode(m.mealType).label} · ${m.summary}',
                              subtitle: [
                                DateFormat(m.timePrecision == 'date' ? 'M月d日' : 'M月d日 HH:mm')
                                    .format(mealLocalTime(m)),
                                if (m.caloriesKcal != null) '${m.caloriesKcal!.round()} kcal',
                              ].join(' · '),
                              onDismissed: () {
                                final repo = ref.read(dailyHabitsRepositoryProvider);
                                repo?.softDeleteMeal(m.id);
                                showUndoSnackBar(
                                  context,
                                  message: '已删除 ${m.summary}',
                                  onUndo: () => repo?.restoreMeal(m.id),
                                );
                              },
                            ),
                        ],
                      ),
                    if (mealLogs.length == _pageLimit)
                      TextButton(
                        onPressed: () => setState(() => _pageLimit += 40),
                        child: const Text('加载更多饮食记录'),
                      ),
                  ] else if (_tab == 2) ...[
                    SleepPanel(
                      end: selected,
                      sessions: sleepList,
                      onRemove: (s) {
                        final repo = ref.read(sleepWorkoutRepositoryProvider);
                        repo?.softDeleteSleep(s.id);
                        showUndoSnackBar(
                          context,
                          message: '已删除 ${formatMinutesHm(s.totalMinutes)} 睡眠记录',
                          onUndo: () => repo?.restoreSleep(s.id),
                        );
                      },
                    ),
                  ] else ...[
                    ActivityWeek(end: now, minutes: workoutBars, summary: weeklyWorkouts),
                    const SizedBox(height: 22),

                    if (workouts.isEmpty)
                      const PulseEmptyState(
                        icon: Icons.directions_run_rounded,
                        accentColor: PulseColors.workout,
                        title: '暂无运动记录',
                      )
                    else
                      GroupedListCard(
                        dividerIndent: 62,
                        children: [
                          for (final WorkoutRecord w in workouts.take(_workoutLimit))
                            RecordListTile(
                              dismissKey: ValueKey('workout_${w.id}'),
                              onTap: () => showWorkoutDetails(context, ref, w),
                              trailing: w.avgHr == null && w.maxHr == null
                                  ? const Icon(Icons.chevron_right_rounded, size: 16)
                                  : Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.favorite_rounded,
                                          size: 13,
                                          color: PulseColors.vitals,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          w.avgHr != null
                                              ? '均 ${w.avgHr!.round()}'
                                              : '峰 ${w.maxHr!.round()}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                              leading: SolidIconBadge(
                                icon: WorkoutActivityType.fromCode(w.activityType).icon,
                                startColor: PulseColors.workout,
                                endColor: PulseColors.workoutLight,
                              ),
                              title:
                                  '${WorkoutActivityType.fromCode(w.activityType).label} · ${(w.durationSeconds / 60).round()} 分钟',
                              subtitle: [
                                DateFormat('M月d日 HH:mm').format(workoutStartLocal(w)),
                                if (w.distanceMeters != null)
                                  '${(w.distanceMeters! / 1000).toStringAsFixed(2)} km',
                                if (w.caloriesKcal != null) '${w.caloriesKcal!.round()} kcal',
                              ].join(' · '),
                              onDismissed: () {
                                final repo = ref.read(sleepWorkoutRepositoryProvider);
                                repo?.softDeleteWorkout(w.id);
                                showUndoSnackBar(
                                  context,
                                  message:
                                      '已删除 ${WorkoutActivityType.fromCode(w.activityType).label} 记录',
                                  onUndo: () => repo?.restoreWorkout(w.id),
                                );
                              },
                            ),
                        ],
                      ),
                    if (workouts.length > _workoutLimit)
                      TextButton.icon(
                        onPressed: () => setState(() => _workoutLimit += 16),
                        icon: const Icon(Icons.expand_more_rounded),
                        label: const Text('更多运动'),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
