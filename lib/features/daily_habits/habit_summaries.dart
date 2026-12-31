import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../workouts_sleep/sleep_workout_models.dart';

import 'sky_scene.dart';

const _digits = [FontFeature.tabularFigures()];

class NutritionOverview extends StatelessWidget {
  const NutritionOverview({
    super.key,
    required this.meals,
    required this.day,
    required this.onCamera,
  });
  final List<MealLog> meals;
  final DateTime day;
  final VoidCallback onCamera;

  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    final dark = PulseColors.isDark(context);
    final accent = dark ? const Color(0xFFFFBD84) : const Color(0xFFA23C0D);
    double? total(double? Function(MealLog) read) {
      final known = meals.map(read).whereType<double>();
      return known.isEmpty ? null : known.reduce((a, b) => a + b);
    }

    final kcal = total((m) => m.caloriesKcal);
    final macros = [
      ('蛋白质', total((m) => m.proteinG), PulseColors.sleepLight),
      ('碳水', total((m) => m.carbsG), PulseColors.diet),
      ('脂肪', total((m) => m.fatG), PulseColors.workout),
    ];
    final partial = meals.any(
      (m) => m.proteinG == null || m.carbsG == null || m.fatG == null || m.caloriesKcal == null,
    );

    final sum = macros.fold<double>(0, (v, m) => v + (m.$2 ?? 0));
    return BentoCard(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? const [Color(0xff2d231f), Color(0xff46302a)]
            : const [Color(0xfffff7eb), Color(0xffffe2bc)],
      ),
      padding: const EdgeInsets.fromLTRB(18, 18, 16, 18),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.local_fire_department_rounded, size: 18, color: accent),
                        const SizedBox(width: 4),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              DateUtils.isSameDay(day, DateTime.now())
                                  ? '今日摄入'
                                  : '${day.month}/${day.day} 摄入',
                              style: TextStyle(
                                color: accent,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                        if (partial)
                          Tooltip(
                            triggerMode: TooltipTriggerMode.tap,
                            message: '只合计已填写的数值',
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 5),
                              child: Icon(Icons.info_outline_rounded, color: accent, size: 16),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          if (kcal != null)
                            AnimatedCountText(
                              value: kcal,
                              style: TextStyle(
                                fontSize: 38,
                                fontWeight: FontWeight.w800,
                                color: ink,
                                fontFeatures: _digits,
                              ),
                            )
                          else
                            Text('—', style: TextStyle(fontSize: 36, color: ink)),
                          Text(
                            ' kcal',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: onCamera,
                      style: FilledButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: dark ? const Color(0xff411d0a) : Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                        minimumSize: const Size(0, 38),
                      ),
                      icon: const Icon(Icons.camera_alt_rounded, size: 19),
                      label: const Text(
                        '拍照记餐',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 5,
                child: TweenAnimationBuilder<double>(
                  duration: PulseMotion.durationOf(context, const Duration(milliseconds: 750)),
                  curve: Curves.easeOutCubic,
                  tween: Tween(begin: 0.0, end: 1.0),
                  builder: (_, t, child) => Transform.rotate(
                    angle: (t - 1) * .43,
                    child: Transform.scale(scale: .83 + .17 * t, child: child),
                  ),
                  child: Image.asset(
                    'assets/meal_bowl.png',
                    cacheWidth: 480,
                    fit: BoxFit.contain,
                    excludeFromSemantics: true,
                  ),
                ),
              ),
            ],
          ),
          if (meals.isNotEmpty) ...[
            const SizedBox(height: 17),
            if (sum > 0)
              Tooltip(
                message: '已记录的营养素克数占比',
                child: TweenAnimationBuilder<double>(
                  duration: PulseMotion.durationOf(context, const Duration(milliseconds: 570)),
                  tween: Tween(begin: 0.0, end: 1.0),
                  curve: Curves.easeOutCubic,
                  builder: (_, t, child) => Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(widthFactor: t, child: child),
                  ),
                  child: Row(
                    children: [
                      for (final m in macros)
                        if ((m.$2 ?? 0) > 0)
                          Expanded(
                            flex: math.max(1, (1000 * m.$2! / sum).round()),
                            child: Container(
                              height: 8,
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              decoration: BoxDecoration(
                                color: m.$3,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Row(
              children: [
                for (final m in macros)
                  Expanded(
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.circle, size: 8, color: m.$3),
                              const SizedBox(width: 5),
                              Text(
                                m.$1,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: dark ? PulseColors.darkInk : PulseColors.archive,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            m.$2 == null ? '—' : '${m.$2!.toStringAsFixed(1)} g',
                            style: TextStyle(
                              fontSize: 17,
                              color: ink,
                              fontFeatures: _digits,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 连线只表示有记录的每日运动时长。空白日可点按核对，不推测训练负荷。
class ActivityWeek extends StatefulWidget {
  const ActivityWeek({super.key, required this.end, required this.minutes, required this.summary});
  final DateTime end;
  final List<double> minutes;
  final WorkoutSummary summary;
  @override
  State<ActivityWeek> createState() => _ActivityWeekState();
}

class _ActivityWeekState extends State<ActivityWeek> {
  int? selected;
  @override
  void didUpdateWidget(covariant ActivityWeek oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!DateUtils.isSameDay(oldWidget.end, widget.end)) selected = null;
  }

  @override
  Widget build(BuildContext context) {
    const green = Color(0xff75f6bd);
    final data = widget.minutes;
    final summary = widget.summary;
    final dates = List.generate(
      7,
      (i) => DateTime(widget.end.year, widget.end.month, widget.end.day + i - 6),
    );
    final focus = selected;
    final date = focus == null ? null : dates[focus];
    final value = focus == null ? summary.totalMinutes : data[focus].round();
    final info = [
      (Icons.directions_run_rounded, '${summary.count} 次', '运动'),
      if (summary.totalDistanceMeters > 0)
        (
          Icons.route_rounded,
          '${(summary.totalDistanceMeters / 1000).toStringAsFixed(1)} km',
          '距离',
        ),
      if (summary.totalCaloriesKcal > 0)
        (Icons.local_fire_department_rounded, '${summary.totalCaloriesKcal.round()} kcal', '热量'),
    ];
    return SkyScene(
      night: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 136,
              child: Align(
                alignment: Alignment.topLeft,
                child: FractionallySizedBox(
                  widthFactor: .58,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12, left: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 43,
                          child: Row(
                            children: [
                              const Icon(Icons.directions_run_rounded, size: 19, color: green),
                              const SizedBox(width: 5),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    date == null ? '近 7 天运动' : '${date.month}/${date.day}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              if (focus != null)
                                IconButton(
                                  onPressed: () => setState(() => selected = null),
                                  tooltip: '查看整周',
                                  icon: const Icon(
                                    Icons.replay_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              if (value == 0)
                                const Text('—', style: TextStyle(color: Colors.white, fontSize: 36))
                              else
                                AnimatedCountText(
                                  value: value.toDouble(),
                                  style: const TextStyle(
                                    fontSize: 38,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    fontFeatures: _digits,
                                    height: 1.14,
                                  ),
                                ),
                              const Text(
                                ' min',
                                style: TextStyle(
                                  color: Color(0xffb4f4de),
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            LayoutBuilder(
              builder: (context, box) {
                void drag(double x) {
                  final next = (7 * x / box.maxWidth).floor().clamp(0, 6);
                  if (next != selected) setState(() => selected = next);
                }

                return GestureDetector(
                  onHorizontalDragStart: (e) => drag(e.localPosition.dx),
                  onHorizontalDragUpdate: (e) => drag(e.localPosition.dx),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        bottom: 30,
                        child: IgnorePointer(
                          child: TweenAnimationBuilder<double>(
                            duration: PulseMotion.durationOf(
                              context,
                              const Duration(milliseconds: 850),
                            ),
                            curve: Curves.easeOutCubic,
                            tween: Tween(begin: 0.0, end: 1.0),
                            builder: (_, t, child) => CustomPaint(
                              painter: _ActivityPainter(
                                data,
                                green,
                                const Color(0xff064c47),
                                focus,
                                t,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (final (i, d) in dates.indexed)
                            Expanded(
                              child: Semantics(
                                button: true,
                                selected: focus == i,
                                label:
                                    '${d.month}月${d.day}日，${data[i] > 0 ? "${data[i].round()} 分钟" : "无运动记录"}',
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => setState(() => selected = i == focus ? null : i),
                                  child: Column(
                                    children: [
                                      const SizedBox(height: 75),
                                      AnimatedContainer(
                                        duration: PulseMotion.durationOf(context, PulseMotion.fast),
                                        width: 32,
                                        height: 26,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: focus == i ? green : Colors.transparent,
                                          borderRadius: BorderRadius.circular(11),
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            DateUtils.isSameDay(d, DateTime.now())
                                                ? '今天'
                                                : '一二三四五六日'[d.weekday - 1],
                                            style: TextStyle(
                                              color: focus == i
                                                  ? const Color(0xff064c47)
                                                  : const Color(0xffbef3e0),
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
            if (summary.count > 0 && focus == null) ...[
              const Divider(height: 20, color: Color(0x33ffffff)),
              Row(
                children: [
                  for (final (icon, amount, name) in info)
                    Expanded(
                      child: Tooltip(
                        message: name,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(icon, color: green, size: 18),
                                const SizedBox(width: 5),
                                Text(
                                  amount,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActivityPainter extends CustomPainter {
  const _ActivityPainter(this.data, this.color, this.surface, this.selected, this.phase);
  final double phase;
  final List<double> data;
  final Color color, surface;
  final int? selected;
  @override
  void paint(Canvas canvas, Size size) {
    final peak = math.max(1.0, data.reduce(math.max));
    final gap = size.width / 7, base = size.height - 11;
    final points = [
      for (final (i, value) in data.indexed)
        Offset((i + .5) * gap, base - (base - 12) * value / peak * phase),
    ];
    final guide = Paint()
      ..color = color.withValues(alpha: .12)
      ..strokeWidth = 1;
    for (final p in points) {
      canvas.drawLine(Offset(p.dx, 6), Offset(p.dx, base), guide);
    }
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i], mid = (a.dx + b.dx) / 2;
      line.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final area = Path.from(line)
      ..lineTo(points.last.dx, base)
      ..lineTo(points.first.dx, base)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .28), color.withValues(alpha: .02)],
        ).createShader(Offset.zero & size),
    );
    final metric = line.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * phase),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeCap = StrokeCap.round,
    );
    for (final (i, p) in points.indexed) {
      if (phase < i / 6) continue;
      if (selected == i) canvas.drawCircle(p, 11, Paint()..color = color.withValues(alpha: .18));
      canvas.drawCircle(p, selected == i ? 6 : 4.5, Paint()..color = color);
      if (selected != i) canvas.drawCircle(p, 2.5, Paint()..color = surface);
    }
  }

  @override
  bool shouldRepaint(_ActivityPainter old) =>
      old.phase != phase ||
      old.selected != selected ||
      old.color != color ||
      old.surface != surface ||
      !listEquals(old.data, data);
}

class HabitTabs extends StatelessWidget {
  const HabitTabs({super.key, required this.selected, required this.onSelect});
  final int selected;
  final ValueChanged<int> onSelect;
  static const entries = [
    ('喝水', Icons.water_drop_rounded, PulseColors.water),
    ('饮食', Icons.restaurant_rounded, PulseColors.diet),
    ('睡眠', Icons.bedtime_rounded, PulseColors.sleep),
    ('运动', Icons.directions_run_rounded, PulseColors.workout),
  ];
  @override
  Widget build(BuildContext context) {
    final dark = PulseColors.isDark(context);
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: PulseColors.sunkenOf(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedAlign(
            duration: PulseMotion.durationOf(context, const Duration(milliseconds: 280)),
            curve: Curves.easeOutCubic,
            alignment: Alignment(-1 + selected * 2 / 3, 0),
            child: FractionallySizedBox(
              widthFactor: .25,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: PulseColors.surfaceOf(context),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: dark
                      ? null
                      : const [
                          BoxShadow(color: Color(0x110f172a), offset: Offset(0, 2), blurRadius: 7),
                        ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final (i, tab) in entries.indexed)
                Expanded(
                  child: Semantics(
                    selected: i == selected,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onSelect(i),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TweenAnimationBuilder<double>(
                                  key: ValueKey(i == selected),
                                  tween: Tween(begin: 0.0, end: 1.0),
                                  duration: PulseMotion.durationOf(
                                    context,
                                    const Duration(milliseconds: 440),
                                  ),
                                  builder: (_, t, child) => Transform.translate(
                                    offset: Offset(
                                      0,
                                      i == selected ? -3 * math.sin(math.pi * t) : 0,
                                    ),
                                    child: child,
                                  ),
                                  child: Icon(
                                    tab.$2,
                                    size: 17,
                                    color: i == selected
                                        ? (dark ? Color.lerp(tab.$3, Colors.white, .3) : tab.$3)
                                        : PulseColors.mutedOf(context),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  tab.$1,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                                    color: i == selected
                                        ? PulseColors.inkOf(context)
                                        : PulseColors.mutedOf(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
