import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/calendar_days.dart';
import '../../core/widgets/pulse_ui.dart';
import '../../core/database/app_database.dart';
import '../workouts_sleep/sleep_workout_models.dart';
import 'daily_habits_repository.dart';
import 'sky_scene.dart';

class WeekBars extends StatefulWidget {
  WeekBars.water({super.key, required this.end, required List<WaterLog> logs})
    : water = true,
      onDay = null,
      naps = const [],
      values = dailyTotals(end, logs, waterLocalTime, (l) => l.amountMl);
  WeekBars.sleep({super.key, required this.end, required List<SleepSession> logs, this.onDay})
    : water = false,
      naps = dailyTotals(
        end,
        logs.where((s) => s.sleepType == SleepType.nap.code).toList(),
        sleepWakeLocalDate,
        (s) => s.totalMinutes,
      ),
      values = dailyTotals(
        end,
        logs.where((s) => s.sleepType == SleepType.main.code).toList(),
        sleepWakeLocalDate,
        (s) => s.totalMinutes,
      );
  final DateTime end;
  final bool water;
  final List<int?> values, naps;
  final ValueChanged<DateTime?>? onDay;
  @override
  State<WeekBars> createState() => _WeekBarsState();
}

class _WeekBarsState extends State<WeekBars> {
  int? selected;
  @override
  void didUpdateWidget(covariant WeekBars old) {
    super.didUpdateWidget(old);
    if (!DateUtils.isSameDay(old.end, widget.end) || old.water != widget.water) selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final water = widget.water;
    final night = !water;
    final dark = PulseColors.isDark(context);
    final ink = night ? Colors.white : PulseColors.inkOf(context);
    final muted = night ? const Color(0xffd4d2ff) : PulseColors.mutedOf(context);
    final accent = night
        ? const Color(0xffffeaad)
        : (dark ? const Color(0xff96dcff) : PulseColors.waterDeep);
    final dates = List.generate(
      7,
      (i) => DateTime(widget.end.year, widget.end.month, widget.end.day + i - 6),
    );
    final values = widget.values;
    final known = values.whereType<int>().toList();
    final maxValue = known.fold(1, math.max);
    final avg = known.isEmpty ? null : (known.reduce((a, b) => a + b) / known.length).round();
    final focus = selected;
    final napOnly = night && focus != null && values[focus] == null && widget.naps[focus] != null;
    final current = focus == null
        ? avg
        : napOnly
        ? widget.naps[focus]
        : values[focus];
    final title = focus == null
        ? (night ? '7天均值 · 主睡眠' : '7天日均')
        : '${dates[focus].month}/${dates[focus].day}${night ? (napOnly ? " · 午睡" : " · 主睡眠") : ""}';
    void choose(int? i) {
      if (i == selected) return;
      setState(() => selected = i);
      widget.onDay?.call(i == null ? null : dates[i]);
    }

    String format(int? v) => v == null
        ? '无记录'
        : water
        ? '$v 毫升'
        : formatMinutesHm(v);
    final summary = AnimatedSwitcher(
      duration: PulseMotion.durationOf(context, const Duration(milliseconds: 210)),
      layoutBuilder: (current, previous) =>
          Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, .15), end: Offset.zero).animate(animation),
          child: child,
        ),
      ),
      child: FittedBox(
        key: ValueKey(current),
        fit: BoxFit.scaleDown,
        child: Text.rich(
          TextSpan(
            children: [
              if (current == null)
                const TextSpan(text: '—')
              else if (night) ...[
                if (current >= 60) ...[
                  TextSpan(text: '${current ~/ 60}'),
                  TextSpan(
                    text: ' h  ',
                    style: TextStyle(fontSize: 20, color: muted),
                  ),
                ],
                TextSpan(text: (current % 60).toString().padLeft(current >= 60 ? 2 : 1, '0')),
                TextSpan(
                  text: ' m',
                  style: TextStyle(fontSize: 20, color: muted),
                ),
              ] else ...[
                TextSpan(text: '$current'),
                TextSpan(
                  text: ' ml',
                  style: TextStyle(fontSize: 15, color: muted),
                ),
              ],
            ],
          ),
          semanticsLabel: format(current),
          style: TextStyle(
            fontSize: night ? 38 : 25,
            height: 1.14,
            color: ink,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          night
              ? (napOnly ? Icons.wb_sunny_rounded : Icons.bedtime_rounded)
              : Icons.water_drop_rounded,
          color: accent,
          size: 17,
        ),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: night ? ink : muted),
        ),
      ],
    );
    final tooltip = night ? '按醒来日期统计主睡眠，金点表示午睡' : '仅按有记录的日期计算';
    final chart = LayoutBuilder(
      builder: (context, box) {
        void drag(double offset) => choose((offset * 7 / box.maxWidth).floor().clamp(0, 6));
        return GestureDetector(
          onHorizontalDragStart: (d) => drag(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => drag(d.localPosition.dx),
          child: Row(
            children: [
              for (final (i, date) in dates.indexed)
                Expanded(
                  child: Semantics(
                    selected: focus == i,
                    button: true,
                    excludeSemantics: true,
                    label:
                        '${date.month}月${date.day}日，${night ? "主睡眠" : ""}${format(values[i])}${night && widget.naps[i] != null ? "，午睡${format(widget.naps[i])}" : ""}',
                    onTap: () => choose(focus == i ? null : i),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => choose(focus == i ? null : i),
                      child: Column(
                        children: [
                          _DayColumn(
                            key: ValueKey((water, date)),
                            index: i,
                            water: water,
                            fraction: (values[i] ?? 0) / maxValue,
                            missing: values[i] == null,
                            dimmed: focus != null && focus != i,
                            active: focus == i,
                          ),
                          const SizedBox(height: 6),
                          AnimatedContainer(
                            duration: PulseMotion.durationOf(context, PulseMotion.fast),
                            alignment: Alignment.center,
                            width: 32,
                            height: 26,
                            decoration: BoxDecoration(
                              color: focus == i ? accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                DateUtils.isSameDay(date, DateTime.now())
                                    ? '今天'
                                    : '一二三四五六日'[date.weekday - 1],
                                style: TextStyle(
                                  color: focus == i
                                      ? (night || dark ? const Color(0xff221d46) : Colors.white)
                                      : muted,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          if (night)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Icon(
                                Icons.circle,
                                size: 5,
                                color: widget.naps[i] != null ? accent : Colors.transparent,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
    final reset = IconButton(
      tooltip: '查看整周',
      onPressed: () => choose(null),
      icon: Icon(Icons.replay_rounded, size: 20, color: ink),
    );
    if (night) {
      return SkyScene(
        night: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 13),
          child: Column(
            children: [
              SizedBox(
                height: 138,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: FractionallySizedBox(
                    widthFactor: .60,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 8, top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 43,
                            child: Row(
                              children: [
                                Flexible(
                                  child: Tooltip(
                                    message: tooltip,
                                    child: FittedBox(fit: BoxFit.scaleDown, child: label),
                                  ),
                                ),
                                if (focus != null) reset,
                              ],
                            ),
                          ),
                          summary,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              chart,
            ],
          ),
        ),
      );
    }
    return BentoCard(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  Flexible(
                    child: Tooltip(
                      message: tooltip,
                      child: FittedBox(fit: BoxFit.scaleDown, child: label),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(alignment: Alignment.centerRight, child: summary),
                  ),
                  if (focus != null) reset,
                ],
              ),
            ),
          ),
          chart,
        ],
      ),
    );
  }
}

class _DayColumn extends StatelessWidget {
  const _DayColumn({
    super.key,
    required this.fraction,
    required this.index,
    required this.water,
    required this.dimmed,
    required this.missing,
    required this.active,
  });
  final double fraction;
  final int index;
  final bool water, dimmed, missing, active;
  @override
  Widget build(BuildContext context) {
    final duration = PulseMotion.durationOf(context, Duration(milliseconds: water ? 460 : 760));
    final start = water ? 0.0 : index * .038;
    const radius = BorderRadius.all(Radius.circular(11));
    final track = water ? PulseColors.sunkenOf(context) : const Color(0x20e8deff);
    return AnimatedOpacity(
      opacity: dimmed ? .42 : 1,
      duration: PulseMotion.durationOf(context, PulseMotion.fast),
      child: SizedBox(
        height: water ? 53 : 61,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            width: water ? 20 : 18,
            height: missing ? 6 : null,
            alignment: Alignment.bottomCenter,
            decoration: BoxDecoration(color: track, borderRadius: radius),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: duration == Duration.zero ? fraction : 0.0, end: fraction),
              duration: duration,
              curve: Interval(start, water ? 1.0 : start + .77, curve: Curves.easeOutCubic),
              builder: (context, value, child) => FractionallySizedBox(
                key: ValueKey('week-fill-$index'),
                heightFactor: value,
                widthFactor: 1,
                child: child,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: water
                        ? const [Color(0xff68dbff), Color(0xff167bfa)]
                        : active
                        ? const [Color(0xfffff4ca), Color(0xffffc46f)]
                        : const [Color(0xffe1dbff), Color(0xff9787ff)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
