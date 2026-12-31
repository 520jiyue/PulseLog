import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'pulse_motion.dart';

/// 某一天包含的数据域圆点集合。
class DayActivityDots {
  const DayActivityDots({
    this.hasWater = false,
    this.hasMeal = false,
    this.hasSleep = false,
    this.hasWorkout = false,
  });

  final bool hasWater;
  final bool hasMeal;
  final bool hasSleep;
  final bool hasWorkout;

  List<Color> get colors => [
    if (hasWater) PulseColors.water,
    if (hasMeal) PulseColors.diet,
    if (hasSleep) PulseColors.sleep,
    if (hasWorkout) PulseColors.workout,
  ];

  bool get isEmpty => !hasWater && !hasMeal && !hasSleep && !hasWorkout;
}

/// 现代可左右滑动周历 + 滑动胶囊选中态 + 多域小圆点 + 完整月历弹层。
class WeekDatePicker extends StatefulWidget {
  const WeekDatePicker({
    super.key,
    required this.selectedDay,
    required this.onSelectDay,
    this.dayDots = const {},
    this.onAdd,
  });

  final DateTime selectedDay;
  final VoidCallback? onAdd;
  final ValueChanged<DateTime> onSelectDay;

  /// key 为 [dayKey]（yyyy-m-d），值为当日活跃数据域圆点。
  final Map<String, DayActivityDots> dayDots;

  static String dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  static DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static DateTime mondayOf(DateTime d) {
    final day = dateOnly(d);
    return DateTime(day.year, day.month, day.day - day.weekday + 1);
  }

  @override
  State<WeekDatePicker> createState() => _WeekDatePickerState();
}

class _WeekDatePickerState extends State<WeekDatePicker> {
  static const int _centerPage = 520; // 支持前后各约 10 年周切换
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  late final DateTime _anchorMonday;
  late final PageController _pageCtrl;
  late int _visiblePage;

  @override
  void initState() {
    super.initState();
    _anchorMonday = WeekDatePicker.mondayOf(DateTime.now());
    _visiblePage = _pageForDay(widget.selectedDay);
    _pageCtrl = PageController(initialPage: _visiblePage);
  }

  @override
  void didUpdateWidget(covariant WeekDatePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDay = WeekDatePicker.dateOnly(oldWidget.selectedDay);
    final newDay = WeekDatePicker.dateOnly(widget.selectedDay);
    if (oldDay != newDay) {
      final targetPage = _pageForDay(newDay);
      if (targetPage != _visiblePage && _pageCtrl.hasClients) {
        final jump =
            (targetPage - _visiblePage).abs() > 1 || MediaQuery.disableAnimationsOf(context);
        _visiblePage = targetPage;
        if (jump) {
          _pageCtrl.jumpToPage(targetPage);
          return;
        }
        _pageCtrl.animateToPage(
          targetPage,
          duration: PulseMotion.durationOf(context, const Duration(milliseconds: 280)),
          curve: PulseMotion.smooth,
        );
      }
    }
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  int _pageForDay(DateTime day) {
    final monday = WeekDatePicker.mondayOf(day);
    final diffWeeks =
        DateTime.utc(monday.year, monday.month, monday.day)
            .difference(DateTime.utc(_anchorMonday.year, _anchorMonday.month, _anchorMonday.day))
            .inDays ~/
        7;
    return _centerPage + diffWeeks;
  }

  DateTime _mondayForPage(int page) => _plusDays(_anchorMonday, (page - _centerPage) * 7);
  DateTime _plusDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

  void _jumpToToday() {
    HapticFeedback.selectionClick();
    final today = WeekDatePicker.dateOnly(DateTime.now());
    widget.onSelectDay(today);
  }

  Future<void> _openMonthSheet() async {
    HapticFeedback.selectionClick();
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _MonthCalendarSheet(
        initialSelected: WeekDatePicker.dateOnly(widget.selectedDay),
        dayDots: widget.dayDots,
      ),
    );
    if (picked != null && mounted) {
      widget.onSelectDay(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = WeekDatePicker.dateOnly(DateTime.now());
    final selected = WeekDatePicker.dateOnly(widget.selectedDay);
    final isToday = selected == today;
    final date =
        '${selected.year == today.year ? "" : "${selected.year}年"}${selected.month}月${selected.day}日';
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final isDark = PulseColors.isDark(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _openMonthSheet,
                    style: TextButton.styleFrom(
                      foregroundColor: ink,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(48, 48),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isToday) ...[
                            Text(
                              '今日',
                              style: TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                color: ink,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Text(
                            date,
                            style: TextStyle(
                              fontSize: isToday ? 16 : 23,
                              fontWeight: isToday ? FontWeight.w600 : FontWeight.w800,
                              color: isToday ? muted : ink,
                            ),
                          ),
                          Icon(Icons.expand_more_rounded, color: muted, size: 21),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (!isToday)
                TextButton(
                  key: const ValueKey('back_today'),
                  onPressed: _jumpToToday,
                  child: const Text('回今天'),
                ),
              if (widget.onAdd != null)
                PulseAddButton(
                  onPressed: widget.onAdd!,
                  label: selected.isBefore(today) ? '补记' : '记录',
                ),
            ],
          ),
        ),
        // 可左右滑动的周历条（内含滑动胶囊高亮指示器）
        Container(
          height: 76,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          decoration: BoxDecoration(
            color: PulseColors.surfaceOf(context),
            borderRadius: BorderRadius.circular(22),
            border: isDark ? Border.all(color: PulseColors.darkHairline, width: 0.7) : null,
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: PageView.builder(
            controller: _pageCtrl,
            physics: const BouncingScrollPhysics(parent: PageScrollPhysics()),
            onPageChanged: (page) {
              if (_visiblePage == page) return;
              HapticFeedback.selectionClick();
              setState(() => _visiblePage = page);
              // 切换周时若当前选中日期不在新周内，智能切到同一星期几（若是今天所在周则优先回今天）
              final newMonday = _mondayForPage(page);
              final todayMonday = WeekDatePicker.mondayOf(today);
              if (newMonday == todayMonday) {
                widget.onSelectDay(today);
              } else {
                widget.onSelectDay(_plusDays(newMonday, selected.weekday - 1));
              }
            },
            itemBuilder: (context, page) {
              final monday = _mondayForPage(page);
              final selectedIdx = selected.weekday - 1;
              final hasSelectedInWeek = WeekDatePicker.mondayOf(selected) == monday;
              final week = List.generate(7, (i) => _plusDays(monday, i));

              return LayoutBuilder(
                builder: (context, constraints) {
                  final slotW = constraints.maxWidth / 7;
                  return Stack(
                    children: [
                      // 丝滑水平滑动的选中胶囊背景
                      if (hasSelectedInWeek)
                        Positioned(
                          left: 0,
                          width: slotW,
                          top: 2,
                          bottom: 2,
                          child: AnimatedSlide(
                            duration: PulseMotion.durationOf(
                              context,
                              const Duration(milliseconds: 190),
                            ),
                            curve: PulseMotion.smooth,
                            offset: Offset(selectedIdx.toDouble(), 0),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF28344E) : ink,
                                borderRadius: BorderRadius.circular(16),
                                boxShadow: isDark
                                    ? null
                                    : [
                                        BoxShadow(
                                          color: ink.withValues(alpha: 0.16),
                                          blurRadius: 8,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                              ),
                            ),
                          ),
                        ),

                      // 7 天单元格
                      Row(
                        children: [
                          for (var i = 0; i < 7; i++)
                            Expanded(
                              child: _WeekDayCell(
                                weekdayLabel: _weekdays[i],
                                day: week[i],
                                isSelected: hasSelectedInWeek && selectedIdx == i,
                                isToday: week[i] == today,
                                isFuture: week[i].isAfter(today),
                                dots: widget.dayDots[WeekDatePicker.dayKey(week[i])],
                                onTap: () {
                                  if (week[i] == selected) return;
                                  HapticFeedback.selectionClick();
                                  widget.onSelectDay(week[i]);
                                },
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _WeekDayCell extends StatelessWidget {
  const _WeekDayCell({
    required this.weekdayLabel,
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.isFuture,
    required this.dots,
    required this.onTap,
  });

  final String weekdayLabel;
  final DateTime day;
  final bool isSelected;
  final bool isToday;
  final bool isFuture;
  final DayActivityDots? dots;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final dotColors = dots?.colors ?? const [];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Opacity(
        opacity: (isFuture && !isSelected) ? 0.42 : 1.0,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          decoration: (!isSelected && isToday)
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: PulseColors.water.withValues(alpha: 0.45), width: 1.2),
                )
              : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                weekdayLabel,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: isSelected
                      ? Colors.white.withValues(alpha: 0.72)
                      : (isToday ? PulseColors.water : muted),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? Colors.white : (isToday ? PulseColors.water : ink),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 5,
                child: dotColors.isEmpty
                    ? null
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var k = 0; k < dotColors.length && k < 4; k++) ...[
                            if (k > 0) const SizedBox(width: 2.5),
                            Container(
                              width: 4,
                              height: 4,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected
                                    ? Colors.white.withValues(alpha: 0.9)
                                    : dotColors[k],
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 现代感月历选择底栏弹层。
class _MonthCalendarSheet extends StatefulWidget {
  const _MonthCalendarSheet({required this.initialSelected, required this.dayDots});

  final DateTime initialSelected;
  final Map<String, DayActivityDots> dayDots;

  @override
  State<_MonthCalendarSheet> createState() => _MonthCalendarSheetState();
}

class _MonthCalendarSheetState extends State<_MonthCalendarSheet> {
  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.initialSelected.year, widget.initialSelected.month);
  }

  void _shiftMonth(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
    });
  }

  @override
  Widget build(BuildContext context) {
    final today = WeekDatePicker.dateOnly(DateTime.now());
    final selected = WeekDatePicker.dateOnly(widget.initialSelected);
    final firstDay = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leadingBlanks = firstDay.weekday - 1;
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final isDark = PulseColors.isDark(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: PulseColors.hairlineOf(context),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              IconButton(
                onPressed: () => _shiftMonth(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Center(
                  child: AnimatedSwitcher(
                    duration: PulseMotion.durationOf(context, PulseMotion.fast),
                    child: Text(
                      '${_month.year}年${_month.month}月',
                      key: ValueKey('${_month.year}-${_month.month}'),
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: ink),
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: () => _shiftMonth(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final w in _weekdays)
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: muted),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisSpacing: 6,
              crossAxisSpacing: 4,
              childAspectRatio: 1.0,
            ),
            itemCount: leadingBlanks + daysInMonth,
            itemBuilder: (context, idx) {
              if (idx < leadingBlanks) return const SizedBox.shrink();
              final day = DateTime(_month.year, _month.month, idx - leadingBlanks + 1);
              final isSelected = day == selected;
              final isToday = day == today;
              final isFuture = day.isAfter(today);
              final dotColors = widget.dayDots[WeekDatePicker.dayKey(day)]?.colors ?? const [];

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).pop(day);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? (isDark ? const Color(0xFF28344E) : ink)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    border: (!isSelected && isToday)
                        ? Border.all(color: PulseColors.water.withValues(alpha: 0.6), width: 1.3)
                        : null,
                  ),
                  child: Opacity(
                    opacity: (isFuture && !isSelected) ? 0.38 : 1.0,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '${day.day}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: (isSelected || isToday) ? FontWeight.w800 : FontWeight.w500,
                            color: isSelected ? Colors.white : (isToday ? PulseColors.water : ink),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 3),
                        SizedBox(
                          height: 4,
                          child: dotColors.isEmpty
                              ? null
                              : Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    for (var k = 0; k < dotColors.length && k < 3; k++) ...[
                                      if (k > 0) const SizedBox(width: 2),
                                      Container(
                                        width: 3.5,
                                        height: 3.5,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isSelected ? Colors.white : dotColors[k],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).pop(today);
                  },
                  child: const Text('回到今天'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
