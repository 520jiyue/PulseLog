import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import '../workouts_sleep/sleep_metrics.dart';
import '../workouts_sleep/sleep_workout_models.dart';
import 'week_bars.dart';

String _clock(int ms, int offset) => DateFormat('HH:mm')
    .format(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).add(Duration(minutes: offset)));
String _duration(int n) => n < 60 ? '$n m' : '${n ~/ 60}h ${(n % 60).toString().padLeft(2, "0")}m';

class SleepPanel extends StatefulWidget {
  const SleepPanel({super.key, required this.end, required this.sessions, required this.onRemove});
  final DateTime end;
  final List<SleepSession> sessions;
  final ValueChanged<SleepSession> onRemove;
  @override
  State<SleepPanel> createState() => _SleepPanelState();
}

class _SleepPanelState extends State<SleepPanel> {
  DateTime? selected;
  String? expanded;
  int _limit = 16;
  @override
  void didUpdateWidget(covariant SleepPanel old) {
    super.didUpdateWidget(old);
    if (!DateUtils.isSameDay(old.end, widget.end)) {
      _limit = 16;
      selected = null;
      expanded = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.sessions
        .where((s) => selected == null || DateUtils.isSameDay(sleepWakeLocalDate(s), selected))
        .toList();
    final latest = entries
        .where(
          (s) =>
              s.sleepType == 'main' &&
              !sleepWakeLocalDate(s)
                  .isBefore(DateTime(widget.end.year, widget.end.month, widget.end.day - 6)) &&
              !sleepWakeLocalDate(s).isAfter(widget.end),
        )
        .firstOrNull;
    if (latest != null) {
      entries.remove(latest);
      entries.insert(0, latest);
    }
    final openId = expanded ?? latest?.id;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WeekBars.sleep(
          end: widget.end,
          logs: widget.sessions,
          onDay: (d) => setState(() {
            _limit = 16;
            selected = d;
            expanded = null;
          }),
        ),
        const SizedBox(height: 14),
        if (entries.isEmpty)
          const PulseEmptyState(
            icon: Icons.nights_stay_rounded,
            accentColor: PulseColors.sleep,
            title: '暂无睡眠记录',
          )
        else
          GroupedListCard(
            dividerIndent: 16,
            children: [
              for (final session in entries.take(_limit))
                Dismissible(
                  key: ValueKey('sleep_${session.id}'),
                  direction: DismissDirection.endToStart,
                  onDismissed: (_) {
                    if (expanded == session.id) expanded = null;
                    widget.onRemove(session);
                  },
                  background: Container(
                    color: PulseColors.vitals,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 22),
                    child: const Icon(
                      Icons.delete_outline_rounded,
                      color: Colors.white,
                      semanticLabel: '删除',
                    ),
                  ),
                  child: _NightRow(
                    key: ValueKey(session.id),
                    session: session,
                    expanded: openId == session.id,
                    onToggle: () =>
                        setState(() => expanded = openId == session.id ? '' : session.id),
                  ),
                ),
            ],
          ),
        if (entries.length > _limit)
          TextButton.icon(
            onPressed: () => setState(() => _limit += 16),
            icon: const Icon(Icons.expand_more_rounded),
            label: const Text('更多睡眠'),
          ),
      ],
    );
  }
}

class _NightRow extends StatelessWidget {
  const _NightRow({
    super.key,
    required this.session,
    required this.expanded,
    required this.onToggle,
  });
  final SleepSession session;
  final bool expanded;
  final VoidCallback onToggle;
  @override
  Widget build(BuildContext context) {
    final s = session;
    final ink = PulseColors.inkOf(context), muted = PulseColors.mutedOf(context);
    final nap = s.sleepType == 'nap';
    final mi = s.externalId?.startsWith('mi_sleep_') == true;
    final tint = nap ? const Color(0xffed9529) : PulseColors.sleep;
    final date = DateFormat('M/d').format(sleepWakeLocalDate(s));
    final stats = SleepMetrics.decode(s.stagesJson);
    final hasStages = s.deepMinutes + s.lightMinutes + s.remMinutes > 0;
    final canOpen = hasStages || stats.isNotEmpty || s.sleepScore != null;
    final visible = expanded && canOpen;
    final start = _clock(s.startAt, s.tzOffsetMinutes), end = _clock(s.endAt, s.endOffsetMinutes);
    return Column(
      children: [
        Semantics(
          button: canOpen,
          expanded: canOpen ? visible : null,
          label:
              '$date，${nap ? "午睡" : "主睡眠"}，$start 至 $end，${formatMinutesHm(s.totalMinutes)}${mi ? "，小米运动健康" : ""}',
          child: InkWell(
            onTap: canOpen ? onToggle : null,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tint.withValues(alpha: .12),
                      ),
                      child: Icon(
                        nap ? Icons.wb_sunny_rounded : Icons.bedtime_rounded,
                        size: 21,
                        color: !nap && PulseColors.isDark(context) ? const Color(0xffbab2ff) : tint,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '$date  ${nap ? "午睡" : "主睡眠"}',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (mi) ...[
                                  const SizedBox(width: 6),
                                  Tooltip(
                                    message: '小米运动健康',
                                    child: Icon(Icons.watch_rounded, size: 15, color: muted),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 4),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(start, style: TextStyle(fontSize: 12.5, color: muted)),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  child: Icon(Icons.east_rounded, size: 14, color: muted),
                                ),
                                Text(end, style: TextStyle(fontSize: 12.5, color: muted)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (!visible || !hasStages)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * .26,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _duration(s.totalMinutes),
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink),
                          ),
                        ),
                      ),
                    if (canOpen) ...[
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: visible ? .5 : 0,
                        duration: PulseMotion.durationOf(context, PulseMotion.fast),
                        child: Icon(Icons.expand_more_rounded, color: muted, size: 20),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: PulseMotion.durationOf(context, PulseMotion.normal),
          curve: PulseMotion.smooth,
          alignment: Alignment.topCenter,
          child: !visible
              ? const SizedBox(width: double.infinity)
              : Column(
                  children: [
                    if (hasStages) _StageWheel(session: s),
                    if (stats.isNotEmpty || s.sleepScore != null)
                      _NightSignals(stats: stats, score: s.sleepScore),
                  ],
                ),
        ),
      ],
    );
  }
}

class _StageWheel extends StatefulWidget {
  const _StageWheel({required this.session});
  final SleepSession session;
  @override
  State<_StageWheel> createState() => _StageWheelState();
}

class _StageWheelState extends State<_StageWheel> {
  int? focus;
  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    final dark = PulseColors.isDark(context);
    final s = widget.session;
    final values = [
      s.deepMinutes,
      s.lightMinutes,
      s.remMinutes,
      s.awakeMinutes,
    ].map((v) => math.max(v, 0)).toList();
    const labels = ['深睡', '浅睡', 'REM', '清醒'];
    final colors = [
      dark ? const Color(0xff9482ff) : const Color(0xff5544cc),
      const Color(0xff9284fc),
      const Color(0xff68c9ed),
      const Color(0xffffb44d),
    ];
    if (dark) colors[1] = const Color(0xffc0b8ff);
    final total = values.reduce((a, b) => a + b);
    final i = focus;
    void select(int? index) => setState(() => focus = focus == index ? null : index);
    final wheel = LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(150.0, constraints.maxWidth);
        return SizedBox.square(
          dimension: side,
          child: Semantics(
            label: i == null ? formatMinutesHm(s.totalMinutes) : '${labels[i]} ${values[i]} 分钟',
            button: true,
            onTap: () => select(
              i == null
                  ? 0
                  : i == 3
                  ? null
                  : i + 1,
            ),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (e) {
                final delta = e.localPosition - Offset(side / 2, side / 2);
                if (delta.distance < side * .34) {
                  select(null);
                  return;
                }
                final angle = (delta.direction + math.pi / 2) % (math.pi * 2);
                double stop = 0;
                for (int j = 0; j < values.length; j++) {
                  stop += values[j] / math.max(total, 1) * math.pi * 2;
                  if (angle < stop) {
                    select(j);
                    break;
                  }
                }
              },
              child: TweenAnimationBuilder<double>(
                duration: PulseMotion.durationOf(context, const Duration(milliseconds: 820)),
                curve: Curves.easeOutCubic,
                tween: Tween(begin: 0.0, end: 1.0),
                builder: (_, phase, child) =>
                    CustomPaint(painter: _Ring(values, colors, phase, i), child: child),
                child: Center(
                  child: SizedBox(
                    width: side * .62,
                    child: AnimatedSwitcher(
                      duration: PulseMotion.durationOf(context, PulseMotion.fast),
                      child: Column(
                        key: ValueKey(i),
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i == null)
                            Icon(
                              Icons.bedtime_rounded,
                              color: dark ? const Color(0xffb1aaff) : PulseColors.sleep,
                              size: 20,
                            )
                          else
                            Text(
                              labels[i],
                              style: TextStyle(
                                color: ink,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          const SizedBox(height: 3),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              i == null
                                  ? _duration(s.totalMinutes)
                                  : '${(values[i] * 100 / math.max(1, total)).round()}%',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: ink,
                              ),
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
        );
      },
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
      child: Row(
        children: [
          Expanded(flex: 10, child: Center(child: wheel)),
          const SizedBox(width: 18),
          Expanded(
            flex: 10,
            child: Column(
              children: [
                for (int j = 0; j < 4; j++)
                  Semantics(
                    button: true,
                    selected: i == j,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => select(j),
                      child: AnimatedContainer(
                        duration: PulseMotion.durationOf(context, PulseMotion.fast),
                        constraints: const BoxConstraints(minHeight: 40),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(
                          color: i == j ? colors[j].withValues(alpha: .14) : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.circle, color: colors[j], size: 10),
                            const SizedBox(width: 6),
                            Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(labels[j], style: TextStyle(fontSize: 14, color: ink)),
                              ),
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  '${values[j]} 分',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: ink,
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
          ),
        ],
      ),
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.values, this.colors, this.phase, this.focus);
  final List<int> values;
  final List<Color> colors;
  final double phase;
  final int? focus;
  @override
  void paint(Canvas canvas, Size size) {
    final total = values.reduce((a, b) => a + b);
    if (total <= 0) return;
    final center = size.center(Offset.zero);
    double start = 0;
    final arc = Rect.fromCircle(center: center, radius: size.width * .42);
    for (int j = 0; j < 4; j++) {
      final part = values[j] / total * math.pi * 2;
      final gap = math.min(.052, part * .18);
      final drawn = math.min(part, phase * math.pi * 2 - start) - gap;
      if (drawn > 0) {
        canvas.drawArc(
          arc,
          start - math.pi / 2 + gap / 2,
          drawn,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = size.width * (focus == j ? .15 : .115)
            ..color = colors[j].withValues(alpha: focus == null || focus == j ? 1 : .30),
        );
      }
      start += part;
    }
  }

  @override
  bool shouldRepaint(_Ring old) =>
      old.phase != phase || old.focus != focus || old.values != values || old.colors != colors;
}

class _NightSignals extends StatefulWidget {
  const _NightSignals({required this.stats, this.score});
  final Map<String, num> stats;
  final double? score;
  @override
  State<_NightSignals> createState() => _NightSignalsState();
}

class _NightSignalsState extends State<_NightSignals> {
  String? focus;
  @override
  Widget build(BuildContext context) {
    final data = widget.stats, ink = PulseColors.inkOf(context);
    final items = <(String, IconData, Color, String, String)>[];
    for (final (key, title, unit, icon, color) in [
      ('hr', '心率', 'bpm', Icons.favorite_rounded, PulseColors.vitals),
      ('spo2', '血氧', '%', Icons.water_drop_rounded, PulseColors.water),
    ]) {
      final avg = data['avg_$key'], min = data['min_$key'], max = data['max_$key'];
      final range = min != null && max != null && min <= max
          ? '${min.round()}–${max.round()} $unit'
          : '';
      if (avg != null || range.isNotEmpty) {
        items.add((
          key,
          icon,
          color,
          avg == null ? range : '${avg.round()} $unit',
          [
            if (avg != null) '平均$title ${avg.round()} $unit',
            if (range.isNotEmpty) '$title范围 $range',
          ].join('  ·  '),
        ));
      }
    }
    if (data['awake_count'] != null) {
      items.add((
        'awake',
        Icons.visibility_rounded,
        const Color(0xffed9529),
        '${data["awake_count"]} 次',
        '清醒 ${data["awake_count"]} 次',
      ));
    }
    if (widget.score != null) {
      items.add((
        'score',
        Icons.stars_rounded,
        PulseColors.sleepLight,
        '${widget.score!.round()}',
        '睡眠评分 ${widget.score!.round()}',
      ));
    }
    if (items.isEmpty) return const SizedBox.shrink();
    final detail = items.where((e) => e.$1 == focus).firstOrNull;
    return Column(
      children: [
        Divider(height: 1, indent: 16, endIndent: 16, color: PulseColors.hairlineOf(context)),
        Row(
          children: [
            for (final item in items)
              Expanded(
                child: Semantics(
                  label: item.$5,
                  selected: item.$1 == focus,
                  button: true,
                  child: InkWell(
                    onTap: () => setState(() => focus = focus == item.$1 ? null : item.$1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 16),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0.0, end: 1.0),
                              key: ValueKey(item.$1 == focus),
                              duration: PulseMotion.durationOf(
                                context,
                                const Duration(milliseconds: 740),
                              ),
                              builder: (_, t, child) => Transform.scale(
                                scale: 1 + .21 * math.sin(math.pi * t * 4) * math.sin(math.pi * t),
                                child: child,
                              ),
                              child: Icon(item.$2, size: 18, color: item.$3),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              item.$4,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (detail != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Text(detail.$5, style: TextStyle(fontSize: 13, color: ink)),
          ),
      ],
    );
  }
}
