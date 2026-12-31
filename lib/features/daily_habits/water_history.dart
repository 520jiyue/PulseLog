import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';
import 'daily_habits_repository.dart';

class WaterDay {
  WaterDay(this.date);

  final DateTime date;
  final logs = <WaterLog>[];
  final hours = List<int>.filled(24, 0);
  int total = 0;

  DateTime get latest => waterLocalTime(logs.first);

  static List<WaterDay> group(List<WaterLog> rows) {
    final days = <DateTime, WaterDay>{};
    for (final log in rows) {
      if (log.deletedAt != null) continue;
      final time = waterLocalTime(log);
      final key = DateTime.utc(time.year, time.month, time.day);
      final day = days.putIfAbsent(key, () => WaterDay(key));
      day.logs.add(log);
      day.hours[time.hour] += log.amountMl;
      day.total += log.amountMl;
    }
    for (final d in days.values) {
      d.logs.sort((a, b) {
        final cmp = waterLocalTime(b).compareTo(waterLocalTime(a));
        return cmp == 0 ? b.id.compareTo(a.id) : cmp;
      });
    }
    return days.values.toList()..sort((a, b) => b.date.compareTo(a.date));
  }

  void open(BuildContext context) =>
      Navigator.of(context).push(PulsePageRoute<void>(builder: (_) => WaterDayScreen(date: date)));
}

class WaterHours extends StatelessWidget {
  const WaterHours(this.hours, {super.key, this.height = 26, this.peak});
  final List<int> hours;
  final double height;
  final int? peak;

  @override
  Widget build(BuildContext context) {
    final maxMl = math.max(1, peak ?? hours.reduce(math.max));
    final quiet = PulseColors.hairlineOf(context);
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: PulseMotion.durationOf(context, const Duration(milliseconds: 520)),
          curve: PulseMotion.smooth,
          builder: (_, t, _) => CustomPaint(painter: _HoursPainter(hours, maxMl, quiet, t)),
        ),
      ),
    );
  }
}

class _HoursPainter extends CustomPainter {
  _HoursPainter(this.hours, this.peak, this.quiet, this.progress);
  final List<int> hours;
  final int peak;
  final Color quiet;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / 24;
    final width = math.min(step * .65, 9.0);
    final paint = Paint();
    for (var i = 0; i < 24; i++) {
      final value = hours[i];
      final h = width + (size.height - width) * (value / peak) * progress;
      final rect = Rect.fromLTWH((i + .5) * step - width / 2, size.height - h, width, h);
      paint.color = value == 0 ? quiet : PulseColors.water;
      paint.shader = value == 0
          ? null
          : const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [PulseColors.waterLight, PulseColors.water],
            ).createShader(rect);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(width / 2)), paint);
    }
  }

  @override
  bool shouldRepaint(_HoursPainter old) =>
      hours != old.hours || peak != old.peak || quiet != old.quiet || progress != old.progress;
}

Widget _clockScale(BuildContext context) => Row(
  mainAxisAlignment: MainAxisAlignment.spaceBetween,
  children: [
    for (final hour in ['0', '6', '12', '18', '24'])
      Text(hour, style: TextStyle(fontSize: 11, color: PulseColors.mutedOf(context))),
  ],
);

class WaterHistory extends ConsumerWidget {
  const WaterHistory({super.key, required this.logs, required this.limit, required this.onMore});
  final List<WaterLog> logs;
  final int limit;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final days = WaterDay.group(logs);
    if (days.isEmpty) {
      return const PulseEmptyState(
        icon: Icons.water_drop_rounded,
        accentColor: PulseColors.water,
        title: '暂无饮水记录',
      );
    }
    final visible = days.take(limit);
    final peak = visible.expand((day) => day.hours).reduce(math.max);
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final muted = PulseColors.mutedOf(context);
    final sub = TextStyle(color: muted, fontSize: 12);
    final main = TextStyle(
      color: PulseColors.inkOf(context),
      fontSize: 15,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    Widget line(Widget date, Widget hours, Widget total) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      child: Row(
        children: [
          Expanded(flex: 25, child: date),
          Expanded(flex: 41, child: hours),
          const SizedBox(width: 8),
          Expanded(flex: 34, child: total),
        ],
      ),
    );
    Widget entry(WaterDay day) {
      final count = day.logs.length;
      final date = switch (today.difference(day.date).inDays) {
        0 => '今天',
        1 => '昨天',
        _ => DateFormat(day.date.year == now.year ? 'MM/dd' : 'yy/MM/dd').format(day.date),
      };
      final content = InkWell(
        key: ValueKey(day.date),
        onTap: () => day.open(context),
        child: line(
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(date, style: main),
                const SizedBox(height: 4),
                Text('$count 次', style: sub),
              ],
            ),
          ),
          WaterHours(day.hours, peak: peak),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${day.total}',
                    style: main.copyWith(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: PulseColors.subtleOf(context), size: 18),
            ],
          ),
        ),
      );
      return Semantics(
        button: true,
        label: '$date，饮水 ${day.total} ml，$count 次，查看明细',
        excludeSemantics: true,
        onTap: () => day.open(context),
        child: count == 1 ? _swipe(context, ref, day.logs.first, content) : content,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: '饮水记录'),
        GroupedListCard(
          dividerIndent: 16,
          children: [
            line(
              Text('日期', style: sub),
              _clockScale(context),
              Padding(
                padding: const EdgeInsets.only(right: 22),
                child: Text('总量 ml', style: sub, textAlign: TextAlign.end),
              ),
            ),
            for (final day in visible) entry(day),
          ],
        ),
        if (days.length > limit) TextButton(onPressed: onMore, child: const Text('加载更多饮水记录')),
      ],
    );
  }
}

Widget _swipe(BuildContext context, WidgetRef ref, WaterLog log, Widget child) {
  return Dismissible(
    key: ValueKey('water_${log.id}'),
    direction: DismissDirection.endToStart,
    background: const ColoredBox(
      color: PulseColors.vitalsHeroStart,
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: EdgeInsets.only(right: 20),
          child: Icon(Icons.delete_outline_rounded, color: Colors.white),
        ),
      ),
    ),
    onDismissed: (_) {
      final repo = ref.read(dailyHabitsRepositoryProvider);
      repo?.softDeleteWater(log.id);
      showUndoSnackBar(
        context,
        message: '已删除 ${DrinkType.fromCode(log.drinkType).label} ${log.amountMl} ml',
        onUndo: () => repo?.restoreWater(log.id),
      );
    },
    child: child,
  );
}

class WaterDayScreen extends ConsumerWidget {
  const WaterDayScreen({super.key, required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window = waterWindowProvider((day: date, limit: null));
    final data = ref.watch(window);
    final muted = PulseColors.mutedOf(context);
    final clock = DateFormat('HH:mm');
    return Scaffold(
      appBar: AppBar(title: const Text('饮水明细')),
      body: SafeArea(
        child: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(window),
              child: const Text('加载失败，点击重试'),
            ),
          ),
          data: (rows) {
            final day = WaterDay.group(rows).where((d) => d.date == date).firstOrNull;
            if (day == null) return const Center(child: Text('当天暂无记录'));
            final maxMl = day.logs.map((w) => w.amountMl).reduce(math.max);
            final byMinute = <(String, String), List<WaterLog>>{};
            for (final w in day.logs) {
              final key = (clock.format(waterLocalTime(w)), w.drinkType);
              (byMinute[key] ??= []).add(w);
            }
            final groups = byMinute.entries.toList();
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 112),
              itemCount: groups.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          DateFormat('yyyy年M月d日').format(date),
                          style: TextStyle(color: muted, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${day.total} ml · ${day.logs.length} 次',
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 18),
                        WaterHours(day.hours, height: 76),
                        const SizedBox(height: 5),
                        _clockScale(context),
                      ],
                    ),
                  );
                }
                final group = groups[index - 1];
                return Material(
                  key: ValueKey(group.key),
                  color: PulseColors.surfaceOf(context),
                  clipBehavior: Clip.antiAlias,
                  borderRadius: BorderRadius.vertical(
                    top: index == 1 ? const Radius.circular(20) : Radius.zero,
                    bottom: index == groups.length ? const Radius.circular(20) : Radius.zero,
                  ),
                  child: _DrinkMinute(logs: group.value, clock: group.key.$1, maxMl: maxMl),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _DrinkMinute extends ConsumerStatefulWidget {
  const _DrinkMinute({required this.logs, required this.clock, required this.maxMl});
  final List<WaterLog> logs;
  final String clock;
  final int maxMl;
  @override
  ConsumerState<_DrinkMinute> createState() => _DrinkMinuteState();
}

class _DrinkMinuteState extends ConsumerState<_DrinkMinute> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final logs = widget.logs;
    final multi = logs.length > 1;
    final type = DrinkType.fromCode(logs.first.drinkType);
    final color = switch (type) {
      DrinkType.tea => PulseColors.workout,
      DrinkType.coffee => PulseColors.diet,
      DrinkType.other => PulseColors.sleep,
      DrinkType.water => PulseColors.water,
    };
    final muted = PulseColors.mutedOf(context);
    final motion = PulseMotion.durationOf(context, PulseMotion.normal);
    final wide = MediaQuery.sizeOf(context).width >= MediaQuery.textScalerOf(context).scale(360);
    Widget amount(int ml) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(
        '$ml ml',
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    );
    Widget bar(int ml) => SizedBox(
      width: 56,
      child: LinearProgressIndicator(
        value: ml / math.max(1, widget.maxMl),
        minHeight: 5,
        borderRadius: BorderRadius.circular(3),
        color: color,
        backgroundColor: PulseColors.hairlineOf(context),
      ),
    );
    final summary = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      child: Row(
        children: [
          SizedBox(
            width: 45,
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(
                widget.clock,
                style: TextStyle(
                  color: muted,
                  fontSize: 13,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Icon(type.icon, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 5,
                  children: [
                    Text(
                      type.label,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    if (multi)
                      Text('×${logs.length}', style: TextStyle(fontSize: 13, color: muted)),
                  ],
                ),
                if (!multi && logs.first.note.isNotEmpty)
                  Text(logs.first.note, style: TextStyle(fontSize: 12, color: muted)),
              ],
            ),
          ),
          const SizedBox(width: 5),
          if (wide && !multi) bar(logs.first.amountMl),
          const SizedBox(width: 6),
          Expanded(flex: 3, child: amount(logs.fold<int>(0, (sum, w) => sum + w.amountMl))),
          SizedBox(
            width: 19,
            child: multi
                ? AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: motion,
                    child: Icon(Icons.expand_more_rounded, size: 19, color: muted),
                  )
                : null,
          ),
        ],
      ),
    );
    if (!multi) return _swipe(context, ref, logs.first, summary);
    final details = !expanded
        ? const SizedBox(width: double.infinity)
        : Column(
            children: [
              for (final (i, w) in logs.indexed)
                _swipe(
                  context,
                  ref,
                  w,
                  Container(
                    padding: const EdgeInsets.fromLTRB(24, 12, 34, 12),
                    color: color.withValues(alpha: .045),
                    child: Row(
                      children: [
                        Text('${i + 1}', style: TextStyle(color: muted, fontSize: 13)),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(w.note, style: TextStyle(color: muted, fontSize: 13)),
                        ),
                        if (wide) bar(w.amountMl),
                        const SizedBox(width: 10),
                        SizedBox(width: 78, child: amount(w.amountMl)),
                      ],
                    ),
                  ),
                ),
            ],
          );
    return Column(
      children: [
        Semantics(
          button: true,
          expanded: expanded,
          child: InkWell(onTap: () => setState(() => expanded = !expanded), child: summary),
        ),
        if (motion == Duration.zero)
          details
        else
          AnimatedSize(
            duration: motion,
            curve: PulseMotion.smooth,
            alignment: Alignment.topCenter,
            child: details,
          ),
      ],
    );
  }
}
