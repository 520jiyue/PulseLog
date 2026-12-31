import '../../core/widgets/record_time.dart';
import '../../core/calendar_days.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../daily_habits/daily_habits_repository.dart';
import '../daily_habits/daily_screen.dart';
import '../daily_habits/water_history.dart';
import '../vitals/blood_pressure.dart';
import '../vitals/vital_day.dart';
import '../daily_habits/sky_scene.dart';
import '../../core/widgets/scene_art.dart';
import '../medical_records/visits/visit_detail_screen.dart';
import '../medical_records/visits/visit_form_screen.dart';
import '../vitals/vital_form_screen.dart';
import '../vitals/vital_models.dart';
import '../vitals/vital_scene.dart';
import '../workouts_sleep/sleep_workout_models.dart';

enum _TimelineCategory {
  all('全部'),
  water('喝水'),
  meal('饮食'),
  sleep('睡眠'),
  workout('运动'),
  vital('体征'),
  visit('病历');

  const _TimelineCategory(this.label);
  final String label;
}

class _TimelineEntry {
  const _TimelineEntry({
    required this.category,
    required this.localTime,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.startColor,
    this.trace,
    this.trailingText,
    this.dateOnly = false,
    this.onTap,
  });

  final _TimelineCategory category;
  final DateTime localTime;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color startColor;
  final Widget? trace;
  final String? trailingText;
  final bool dateOnly;
  final VoidCallback? onTap;
}

/// 今日日常驾驶舱（Tab 0）：周日历条 + 液态波浪喝水 Hero + 2×2 Bento 网格 + 分组动态列表。
class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({super.key});

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  _TimelineCategory _filter = _TimelineCategory.all;
  bool _onlySelectedDay = true;
  int _pageLimit = 24;
  DateTime _selectedDay = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

  DateTime? get _backfill => isToday(_selectedDay) ? null : _selectedDay;
  void _openHabit(int index, {bool startRecording = false}) {
    Navigator.of(context).push(
      PulsePageRoute<void>(
        builder: (_) =>
            DailyScreen(recordDay: _backfill, initialTab: index, startRecording: startRecording),
      ),
    );
  }

  Future<bool> _quickWater(int ml) async {
    final time = await pickRecordTime(context, _selectedDay, '补记饮水');
    if (time == null || !mounted) return false;
    final repo = ref.read(dailyHabitsRepositoryProvider);
    final profile = ref.read(activeProfileIdProvider);
    if (repo == null || profile == null) return false;
    await repo.recordWater(profileId: profile, amountMl: ml, recordedAt: time);
    return true;
  }

  Future<void> _openDatedForm(bool visit, {VitalMetricKind metric = VitalMetricKind.weight}) async {
    final time = await pickRecordTime(context, _selectedDay, visit ? '就诊时间' : '测量时间');
    if (time == null || !mounted) return;
    await Navigator.of(context).push(
      PulsePageRoute<void>(
        builder: (_) => visit
            ? VisitFormScreen(initialTime: time)
            : VitalFormScreen(initialTime: time, initialMetric: metric),
      ),
    );
  }

  void _openQuickAdd() {
    showPulseSheet<void>(
      context: context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('快捷记录', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            Flexible(
              child: GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                mainAxisExtent: MediaQuery.textScalerOf(ctx).scale(15) > 20 ? 92 : 68,
                children: [
                  for (final (index, item) in const [
                    (Icons.water_drop_rounded, '记喝水', PulseColors.water, PulseColors.waterLight),
                    (Icons.restaurant_rounded, '记一餐', PulseColors.diet, PulseColors.dietWarm),
                    (Icons.bedtime_rounded, '记睡眠', PulseColors.sleep, PulseColors.sleepLight),
                    (
                      Icons.directions_run_rounded,
                      '记运动',
                      PulseColors.workout,
                      PulseColors.workoutLight,
                    ),
                    (
                      Icons.monitor_heart_rounded,
                      '记体征',
                      PulseColors.vitals,
                      PulseColors.vitalsLight,
                    ),
                    (Icons.folder_rounded, '记病历', PulseColors.archive, PulseColors.archiveLight),
                  ].indexed)
                    _QuickAddTile(
                      icon: item.$1,
                      label: item.$2,
                      startColor: item.$3,
                      endColor: item.$4,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        if (index < 4) {
                          _openHabit(index, startRecording: true);
                        } else {
                          _openDatedForm(index == 5);
                        }
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final todayWindow = (day: localDay(_selectedDay), limit: null);
    final window = _onlySelectedDay ? todayWindow : (day: null, limit: _pageLimit + 1);
    final waterLogs =
        ref
            .watch(
              _onlySelectedDay
                  ? waterWindowProvider(todayWindow)
                  : waterDaysProvider(_pageLimit + 1),
            )
            .value ??
        const [];
    final waterGoal =
        ref.watch(waterGoalMlStreamProvider).value ?? DailyHabitsRepository.defaultWaterGoalMl;
    final mealLogs = ref.watch(mealWindowProvider(window)).value ?? const [];
    final dots = ref.watch(habitDotsProvider).value ?? const [];
    final sleepList = ref.watch(allSleepStreamProvider).value ?? const [];
    final workouts = ref.watch(allWorkoutsStreamProvider).value ?? const [];
    final vitals =
        ref
            .watch(
              _onlySelectedDay
                  ? vitalWindowProvider(todayWindow)
                  : vitalDaysProvider(_pageLimit + 1),
            )
            .value ??
        const [];
    final visits = ref.watch(allVisitsStreamProvider).value ?? const [];
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);

    final dayWater = sumWaterForDay(
      ref.watch(waterWindowProvider(todayWindow)).value ?? const [],
      _selectedDay,
    );
    final dayMeals = summarizeMealsForDay(
      ref.watch(mealWindowProvider(todayWindow)).value ?? const [],
      _selectedDay,
    );
    final now = DateTime.now();
    final avgSleep = averageMainSleepMinutes(sleepList, nowLocal: _selectedDay);
    final sleepBars = dailyTotals(
      _selectedDay,
      sleepList.where((s) => s.sleepType == SleepType.main.code).toList(),
      sleepWakeLocalDate,
      (s) => s.totalMinutes,
    ).map((v) => (v ?? 0).toDouble()).toList();
    final weeklyWorkouts = summarizeWorkouts(workouts, nowLocal: _selectedDay);

    // 7 天运动分钟柱状图
    final workoutBars = workoutMinutesByDay(workouts, _selectedDay);

    // 体重趋势迷你折线
    final weights = ref.watch(weightTrendProvider(todayWindow.day)).value ?? const [];
    final latestWeight = weights.firstOrNull?.valueNum;
    final weightSpark = weights.reversed.map((e) => e.valueNum).toList();

    // 计算每天包含哪些数据域圆点（水/食/睡/动），传给可滑动周/月历选择器
    final dayDots = <String, DayActivityDots>{};
    void markDot(
      DateTime d, {
      bool water = false,
      bool meal = false,
      bool sleep = false,
      bool workout = false,
    }) {
      final k = WeekDatePicker.dayKey(d);
      final prev = dayDots[k] ?? const DayActivityDots();
      dayDots[k] = DayActivityDots(
        hasWater: prev.hasWater || water,
        hasMeal: prev.hasMeal || meal,
        hasSleep: prev.hasSleep || sleep,
        hasWorkout: prev.hasWorkout || workout,
      );
    }

    for (final dot in dots) {
      markDot(dot.day, water: dot.water, meal: !dot.water);
    }
    for (final s in sleepList) {
      markDot(sleepWakeLocalDate(s), sleep: true);
    }
    for (final w in workouts) {
      markDot(workoutStartLocal(w), workout: true);
    }

    final today = WeekDatePicker.dateOnly(now);
    final selectedOnly = WeekDatePicker.dateOnly(_selectedDay);
    final isViewingToday = selectedOnly == today;

    bool included(DateTime local) =>
        !_onlySelectedDay || WeekDatePicker.dateOnly(local) == selectedOnly;
    final synced = groupSyncedVitals(vitals);
    final paired = groupBloodPressures(vitals);
    final pairedIds = paired.map((g) => g.groupId).toSet();
    final sources = synced.keys.map((k) => k.source).toSet();
    final sourceNames = <String, String>{};
    if (sources.length > 1) {
      final known = ref.watch(dataSourcesStreamProvider).value;
      for (final id in sources) {
        sourceNames[id] =
            known?.where((s) => s.id == id).firstOrNull?.displayName ??
            '设备 ${sourceNames.length + 1}';
      }
    }
    final allEntries = <_TimelineEntry>[
      for (final day in WaterDay.group(waterLogs))
        _TimelineEntry(
          category: _TimelineCategory.water,
          localTime: day.latest,
          title: day.logs.length == 1 ? DrinkType.fromCode(day.logs.first.drinkType).label : '饮水',
          subtitle: day.logs.length == 1 ? day.logs.first.note : '${day.logs.length} 次',
          icon: day.logs.length == 1
              ? DrinkType.fromCode(day.logs.first.drinkType).icon
              : Icons.water_drop_rounded,
          startColor: PulseColors.water,
          trailingText: day.logs.length == 1 ? '+${day.total} ml' : '${day.total} ml',
          trace: day.logs.length > 1 ? WaterHours(day.hours, height: 22) : null,
          onTap: () => day.open(context),
        ),
      for (final m in mealLogs)
        _TimelineEntry(
          category: _TimelineCategory.meal,
          localTime: mealLocalTime(m),
          dateOnly: m.timePrecision == 'date',
          title: m.summary,
          subtitle: MealType.fromCode(m.mealType).label,
          icon: MealType.fromCode(m.mealType).icon,
          startColor: PulseColors.diet,
          trailingText: m.caloriesKcal == null ? null : '${m.caloriesKcal!.round()} kcal',
        ),
      for (final s in sleepList)
        if (included(sleepWakeLocalDate(s)))
          _TimelineEntry(
            category: _TimelineCategory.sleep,
            localTime: DateTime.fromMillisecondsSinceEpoch(
              s.endAt,
              isUtc: true,
            ).add(Duration(minutes: s.endOffsetMinutes)),
            title: SleepType.fromCode(s.sleepType).label,
            subtitle: s.sleepScore == null ? '' : '评分 ${s.sleepScore!.round()}',
            icon: Icons.bedtime_rounded,
            startColor: PulseColors.sleep,
            trailingText: formatMinutesHm(s.totalMinutes),
            onTap: () => Navigator.of(context).push(
              PulsePageRoute<void>(
                builder: (_) => DailyScreen(recordDay: _backfill, initialTab: 2),
              ),
            ),
          ),
      for (final w in workouts)
        if (included(workoutStartLocal(w)))
          _TimelineEntry(
            category: _TimelineCategory.workout,
            localTime: workoutStartLocal(w),
            title: WorkoutActivityType.fromCode(w.activityType).label,
            subtitle: [
              if (w.distanceMeters != null) '${(w.distanceMeters! / 1000).toStringAsFixed(2)} km',
              if (w.caloriesKcal != null) '${w.caloriesKcal!.round()} kcal',
            ].join(' · '),
            icon: WorkoutActivityType.fromCode(w.activityType).icon,
            startColor: PulseColors.workout,
            trailingText: '${(w.durationSeconds / 60).round()} 分钟',
            onTap: () => Navigator.of(context).push(
              PulsePageRoute<void>(
                builder: (_) => DailyScreen(recordDay: _backfill, initialTab: 3),
              ),
            ),
          ),
      for (final entry in synced.entries)
        _TimelineEntry(
          category: _TimelineCategory.vital,
          localTime: vitalLocalTime(entry.value.first),
          title: entry.key.metric == 'daily_min_hr'
              ? '最低心率'
              : VitalMetricKind.tryFromCode(entry.key.metric)!.label,
          subtitle: [
            if (entry.value.length > 1) '${entry.value.length} 次',
            ?sourceNames[entry.key.source],
          ].join(' · '),
          icon: switch (entry.key.metric) {
            'spo2' => Icons.air_rounded,
            'resting_hr' => Icons.monitor_heart_rounded,
            _ => Icons.favorite_rounded,
          },
          startColor: vitalAccent(entry.key.metric),
          trailingText: vitalReading(entry.value.first),
          trace: entry.value.length > 1 ? VitalSampleTrace(entry.value, compact: true) : null,
          onTap: () =>
              Navigator.of(context)
                  .push(PulsePageRoute<void>(builder: (_) => VitalDayScreen(day: entry.key))),
        ),
      for (final bp in paired)
        _TimelineEntry(
          category: _TimelineCategory.vital,
          localTime: bp.localDateTime,
          title: '血压',
          subtitle: bp.note,
          icon: Icons.favorite_rounded,
          startColor: PulseColors.vitals,
          trailingText: '${bp.systolic.round()}/${bp.diastolic.round()} mmHg',
        ),
      for (final r in vitals)
        if (syncedVitalDay(r) == null && !pairedIds.contains(r.measurementGroupId))
          _TimelineEntry(
            category: _TimelineCategory.vital,
            localTime: vitalLocalTime(r),
            title:
                VitalMetricKind.tryFromCode(r.metricType)?.label ??
                switch (r.metricType) {
                  'systolic_bp' => '收缩压',
                  'diastolic_bp' => '舒张压',
                  _ => r.metricType,
                },
            subtitle: r.note,
            icon: VitalMetricKind.tryFromCode(r.metricType)?.icon ?? Icons.favorite_rounded,
            startColor: vitalAccent(r.metricType),
            trailingText: vitalReading(r),
          ),
      for (final v in visits)
        if (included(v.localDateTime))
          _TimelineEntry(
            category: _TimelineCategory.visit,
            localTime: v.localDateTime,
            title: v.visit.hospital,
            subtitle: [
              v.type.label,
              if (v.visit.diagnosis.isNotEmpty) v.visit.diagnosis,
            ].join(' · '),
            icon: v.type.icon,
            startColor: PulseColors.archive,
            trailingText: v.attachmentCount > 0 ? '${v.attachmentCount} 附件' : null,
            onTap: () => Navigator.of(context)
                .push(PulsePageRoute<void>(builder: (_) => VisitDetailScreen(visitId: v.visit.id))),
          ),
    ]..sort((a, b) => b.localTime.compareTo(a.localTime));

    final scopedEntries = _onlySelectedDay
        ? allEntries.where((e) => WeekDatePicker.dateOnly(e.localTime) == selectedOnly).toList()
        : allEntries;

    final entries = _filter == _TimelineCategory.all
        ? scopedEntries
        : scopedEntries.where((e) => e.category == _filter).toList();

    final grouped = <String, List<_TimelineEntry>>{};
    final dayFormat = DateFormat('yyyy年M月d日');
    for (final e in entries.take(_pageLimit)) {
      final key = dayFormat.format(e.localTime);
      grouped.putIfAbsent(key, () => []).add(e);
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
          children: [
            // 可左右滑动的周历 + 滑动胶囊选中态 + 月历弹层
            StaggeredReveal(
              index: 0,
              child: WeekDatePicker(
                selectedDay: _selectedDay,
                onAdd: _openQuickAdd,
                onSelectDay: (d) => setState(() {
                  _selectedDay = d;
                  _pageLimit = 24;
                }),
                dayDots: dayDots,
              ),
            ),
            const SizedBox(height: 14),

            // 液态波浪渐变喝水 Hero（独立光栅层）
            StaggeredReveal(
              index: 1,
              child: RepaintBoundary(
                child: WaterWaveHeroCard(
                  currentMl: dayWater,
                  goalMl: waterGoal,
                  subtitle: dayWater >= waterGoal
                      ? (isViewingToday
                            ? '今日饮水目标已达成'
                            : '${DateFormat('M月d日').format(selectedOnly)}目标已达成')
                      : '距目标还差 ${waterGoal - dayWater} ml',
                  onQuickAdd: _quickWater,
                  onTapGoal: () => _openHabit(0),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // 记录与趋势以选择的日期为截止日。
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _OverviewTile(
                    type: _TimelineCategory.meal,
                    title: '饮食',
                    icon: Icons.restaurant_rounded,
                    value: '${dayMeals.meals.length}',
                    unit: '餐',
                    detail: dayMeals.hasCalories
                        ? '${dayMeals.totalCalories.round()} kcal'
                        : dayMeals.meals.isEmpty
                        ? '还没记餐'
                        : '未记录热量',
                    onTap: () => _openHabit(1),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _OverviewTile(
                    title: '睡眠',
                    icon: Icons.bedtime_rounded,
                    type: _TimelineCategory.sleep,
                    value: avgSleep == null ? '—' : (avgSleep / 60).toStringAsFixed(1),
                    unit: avgSleep == null ? '' : 'h',
                    detail: '7 天均值 · 主睡眠',
                    chart: MiniBarSparkline(
                      values: sleepBars,
                      color: const Color(0xffc5baff),
                      height: 21,
                    ),
                    onTap: () => _openHabit(2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _OverviewTile(
                    title: '运动',
                    icon: Icons.directions_run_rounded,
                    type: _TimelineCategory.workout,
                    value: '${weeklyWorkouts.totalMinutes}',
                    unit: '分',
                    detail: '近 7 天 · ${weeklyWorkouts.count} 次',
                    chart: MiniBarSparkline(
                      values: workoutBars,
                      color: const Color(0xff87ecc2),
                      height: 21,
                    ),
                    onTap: () => _openHabit(3),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _OverviewTile(
                    title: '体重',
                    icon: Icons.monitor_weight_rounded,
                    type: _TimelineCategory.vital,
                    kg: latestWeight,
                    value: latestWeight?.toStringAsFixed(1) ?? '—',
                    unit: latestWeight == null ? '' : 'kg',
                    detail: weightSpark.length >= 2
                        ? '近 ${weightSpark.length} 次 · ${weightSpark.last > weightSpark.first ? "+" : ""}${(weightSpark.last - weightSpark.first).toStringAsFixed(1)} kg'
                        : latestWeight == null
                        ? '记体重'
                        : '最近一次测量',
                    chart: weightSpark.length >= 2
                        ? MiniLineSparkline(
                            values: weightSpark,
                            timestamps: weights.reversed.map((w) => w.recordedAt).toList(),
                            color: const Color(0xffffd4b4),
                            height: 20,
                          )
                        : null,
                    onTap: () => _openDatedForm(false),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: PopupMenuButton<bool>(
                      tooltip: '记录范围',
                      initialValue: _onlySelectedDay,
                      onSelected: (day) => setState(() => _onlySelectedDay = day),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: true, child: Text('当日记录')),
                        PopupMenuItem(value: false, child: Text('全部记录')),
                      ],
                      child: SizedBox(
                        height: 48,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                _onlySelectedDay ? (isViewingToday ? '今日记录' : '当日记录') : '全部记录',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 18,
                                  color: ink,
                                ),
                              ),
                            ),
                            Icon(Icons.expand_more_rounded, color: muted, size: 21),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<_TimelineCategory>(
                  tooltip: '筛选记录',
                  initialValue: _filter,
                  onSelected: (category) => setState(() => _filter = category),
                  itemBuilder: (_) => [
                    for (final c in _TimelineCategory.values)
                      PopupMenuItem(
                        value: c,
                        child: Text(c == _TimelineCategory.all ? '全部分类' : c.label),
                      ),
                  ],
                  child: SizedBox(
                    height: 48,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.filter_list_rounded,
                          size: 19,
                          color: _filter == _TimelineCategory.all ? muted : ink,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _filter == _TimelineCategory.all ? '分类' : _filter.label,
                          style: TextStyle(
                            fontSize: 14,
                            color: _filter == _TimelineCategory.all ? muted : ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            AnimatedSwitcher(
              duration: PulseMotion.durationOf(context, PulseMotion.normal),
              switchInCurve: PulseMotion.smooth,
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.03),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: entries.isEmpty
                  ? PulseEmptyState(
                      key: ValueKey(
                        'empty_${_filter.name}_${_onlySelectedDay}_${selectedOnly.toIso8601String()}',
                      ),
                      icon: Icons.event_note_rounded,
                      accentColor: PulseColors.water,
                      title: _filter != _TimelineCategory.all
                          ? '没有符合条件的记录'
                          : _onlySelectedDay
                          ? '当天还没有记录'
                          : '还没有记录',
                      actionLabel: _filter != _TimelineCategory.all
                          ? '清除筛选'
                          : _onlySelectedDay
                          ? '查看全部日期'
                          : '快捷记录',
                      onAction: _filter != _TimelineCategory.all
                          ? () => setState(() => _filter = _TimelineCategory.all)
                          : _onlySelectedDay
                          ? () => setState(() => _onlySelectedDay = false)
                          : _openQuickAdd,
                    )
                  : Column(
                      key: ValueKey(
                        'list_${_filter.name}_${_onlySelectedDay}_${selectedOnly.toIso8601String()}',
                      ),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final entry in grouped.entries) ...[
                          if (!_onlySelectedDay)
                            Padding(
                              padding: const EdgeInsets.only(top: 6, bottom: 8, left: 4),
                              child: Text(
                                entry.key,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: muted,
                                ),
                              ),
                            ),
                          BentoCard(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: Column(
                              children: [
                                for (var i = 0; i < entry.value.length; i++)
                                  _TimelineAxisRow(
                                    item: entry.value[i],
                                    isFirst: i == 0,
                                    isLast: i == entry.value.length - 1,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                      ],
                    ),
            ),
            if (entries.length > _pageLimit)
              TextButton(
                onPressed: () => setState(() => _pageLimit += 24),
                child: const Text('加载更多记录'),
              ),
          ],
        ),
      ),
    );
  }
}

class _TimelineAxisRow extends StatelessWidget {
  const _TimelineAxisRow({required this.item, required this.isFirst, required this.isLast});

  final _TimelineEntry item;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final lineColor = PulseColors.hairlineOf(context);

    final content = Stack(
      alignment: Alignment.centerLeft,
      children: [
        Positioned(
          left: 68,
          top: 0,
          bottom: 0,
          width: 1,
          child: Column(
            children: [
              Expanded(
                child: ColoredBox(
                  color: isFirst ? Colors.transparent : lineColor,
                  child: const SizedBox.expand(),
                ),
              ),
              Expanded(
                child: ColoredBox(
                  color: isLast ? Colors.transparent : lineColor,
                  child: const SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 44,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.dateOnly ? '—' : DateFormat('HH:mm').format(item.localTime),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: muted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.alphaBlend(
                    item.startColor.withValues(alpha: PulseColors.isDark(context) ? 0.20 : 0.105),
                    PulseColors.surfaceOf(context),
                  ),
                ),
                child: Icon(item.icon, size: 18, color: item.startColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final scale = MediaQuery.textScalerOf(context);
                    final showTrace = item.trace != null && box.maxWidth >= scale.scale(188);
                    final title = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: ink),
                        ),
                        if (item.subtitle.isNotEmpty)
                          Text(
                            item.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                      ],
                    );
                    final value = Text(
                      item.trailingText ?? '',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    );
                    final narrow = box.maxWidth < scale.scale(155);
                    if (narrow && item.trailingText != null) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          title,
                          FittedBox(fit: BoxFit.scaleDown, child: value),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(flex: showTrace ? 4 : 6, child: title),
                        if (showTrace) ...[
                          const SizedBox(width: 4),
                          Expanded(flex: 4, child: item.trace!),
                        ],
                        if (item.trailingText != null) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              minWidth: showTrace ? box.maxWidth * .35 : 0,
                              maxWidth: box.maxWidth * (showTrace ? .38 : .55),
                            ),
                            child: FittedBox(
                              alignment: Alignment.centerRight,
                              fit: BoxFit.scaleDown,
                              child: value,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              SizedBox(
                width: 17,
                child: item.onTap == null
                    ? null
                    : Icon(
                        Icons.chevron_right_rounded,
                        color: PulseColors.subtleOf(context),
                        size: 17,
                      ),
              ),
            ],
          ),
        ),
      ],
    );

    if (item.onTap == null) return content;
    return InkWell(borderRadius: BorderRadius.circular(14), onTap: item.onTap, child: content);
  }
}

class _QuickAddTile extends StatelessWidget {
  const _QuickAddTile({
    required this.icon,
    required this.label,
    required this.startColor,
    required this.endColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color startColor;
  final Color endColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PulsePressable(
      onTap: onTap,
      pressedScale: 0.94,
      enableHaptics: true,
      child: Container(
        decoration: BoxDecoration(
          color: PulseColors.sunkenOf(context),
          borderRadius: BorderRadius.circular(18),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            SolidIconBadge(
              icon: icon,
              startColor: startColor,
              endColor: endColor,
              size: 34,
              iconSize: 17,
              radius: 10,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: PulseColors.inkOf(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewTile extends StatelessWidget {
  const _OverviewTile({
    required this.type,
    required this.title,
    required this.icon,
    required this.value,
    required this.unit,
    required this.detail,
    required this.onTap,
    this.chart,
    this.kg,
  });
  final _TimelineCategory type;
  final String title, value, unit, detail;
  final IconData icon;
  final Widget? chart;
  final double? kg;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final meal = type == _TimelineCategory.meal;
    final dark = PulseColors.isDark(context);
    final ink = meal ? (dark ? const Color(0xffffe9cf) : const Color(0xff5d290c)) : Colors.white;
    final muted = ink.withValues(alpha: .86);
    final accent = switch (type) {
      _TimelineCategory.sleep => const Color(0xffffe8aa),
      _TimelineCategory.workout => const Color(0xff97ffcf),
      _TimelineCategory.meal => dark ? const Color(0xffffbd6b) : const Color(0xffb44709),
      _ => const Color(0xffffccb7),
    };
    final content = Stack(
      children: [
        if (meal)
          Positioned(
            right: 2,
            top: 27,
            bottom: 28,
            left: 0,
            child: Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox(
                widthFactor: .58,
                child: Image.asset(
                  'assets/meal_bowl.png',
                  cacheWidth: 480,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, color: accent, size: 17),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      title,
                      style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 13.5),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              SizedBox(
                height: 38,
                child: FractionallySizedBox(
                  widthFactor: meal
                      ? .46
                      : type == _TimelineCategory.vital
                      ? .62
                      : .7,
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: AnimatedSwitcher(
                      duration: PulseMotion.durationOf(context, const Duration(milliseconds: 230)),
                      transitionBuilder: (child, a) => FadeTransition(
                        opacity: a,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, .15), end: Offset.zero).animate(a),
                          child: child,
                        ),
                      ),
                      child: Text.rich(
                        key: ValueKey(value),
                        TextSpan(
                          text: value,
                          children: [
                            TextSpan(
                              text: ' $unit',
                              style: TextStyle(
                                color: muted,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        style: TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          color: ink,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(height: 22, child: chart == null ? null : RepaintBoundary(child: chart!)),
              const SizedBox(height: 6),
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(17),
                child: FittedBox(
                  alignment: Alignment.centerLeft,
                  fit: BoxFit.scaleDown,
                  child: Text(
                    detail,
                    style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w500),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final scene = switch (type) {
      _TimelineCategory.sleep || _TimelineCategory.workout => SkyScene(
        night: type == _TimelineCategory.sleep,
        compact: true,
        child: content,
      ),
      _TimelineCategory.vital => VitalScene(
        metric: VitalMetricKind.weight,
        kg: kg,
        compact: true,
        child: content,
      ),
      _ => SceneArt(Scene.meal, compact: true, child: content),
    };
    return PulsePressable(
      onTap: onTap,
      child: Semantics(button: true, child: scene),
    );
  }
}
