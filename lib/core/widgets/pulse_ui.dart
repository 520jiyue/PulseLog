import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'pulse_motion.dart';

export 'pulse_motion.dart';
export 'week_date_picker.dart';

/// 纯白无重框卡片（柔和物理阴影，区分背景层与内容层）。
class BentoCard extends StatelessWidget {
  const BentoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.onTap,
    this.gradient,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Gradient? gradient;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isDark = PulseColors.isDark(context);
    final decoration = BoxDecoration(
      color: gradient == null ? (color ?? PulseColors.surfaceOf(context)) : null,
      gradient: gradient,
      borderRadius: BorderRadius.circular(radius),
      border: isDark ? Border.all(color: PulseColors.darkHairline, width: 0.7) : null,
      boxShadow: isDark
          ? null
          : [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.045),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
    );

    final inner = Material(
      color: Colors.transparent,
      child: onTap == null
          ? Padding(padding: padding, child: child)
          : InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(radius),
              child: Padding(padding: padding, child: child),
            ),
    );

    return PulsePressable(
      onTap: onTap,
      pressedScale: 0.972,
      child: Container(decoration: decoration, clipBehavior: Clip.antiAlias, child: inner),
    );
  }
}

/// 分组白底列表容器（Apple Health 风格：组内发丝线分隔，彻底消灭“盒子套盒子”）。
class GroupedListCard extends StatelessWidget {
  const GroupedListCard({
    super.key,
    required this.children,
    this.dividerIndent = 64,
    this.radius = 22,
  });

  final List<Widget> children;
  final double dividerIndent;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final spaced = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        spaced.add(
          Divider(
            height: 1,
            thickness: 0.7,
            indent: dividerIndent,
            color: PulseColors.hairlineOf(context),
          ),
        );
      }
      spaced.add(children[i]);
    }
    return RepaintBoundary(
      child: BentoCard(
        padding: EdgeInsets.zero,
        radius: radius,
        child: Column(children: spaced),
      ),
    );
  }
}

/// 实心渐变圆角图标块（iOS / Apple Health 设置图标质感，白图标清晰醒目）。
class SolidIconBadge extends StatelessWidget {
  const SolidIconBadge({
    super.key,
    required this.icon,
    required this.startColor,
    required this.endColor,
    this.size = 34,
    this.iconSize = 18,
    this.radius = 10,
  });

  final IconData icon;
  final Color startColor;
  final Color endColor;
  final double size;
  final double iconSize;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [startColor, endColor],
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: iconSize, color: Colors.white),
    );
  }
}

/// 统一布局间距常量（适配单行 58dp 悬浮底栏）。
abstract final class PulseLayout {
  static const double gutter = 18;
  static const tabInsets = EdgeInsets.fromLTRB(gutter, 4, gutter, 12);

  /// 副屏 FloatingActionButton 避让单行 SplitMorphBottomDock 的底边距。
  static double fabBottomOffset(BuildContext context) => Navigator.of(context).canPop() ? 0 : 84;

  /// 主滚动列表避让单行悬浮底栏的底边距。
  static const double dockScrollReserve = 104;
}

/// 主标签页的标题、操作按钮和下方卡片共用一条边线。子路由为返回按钮让位。
AppBar pulseTabAppBar(BuildContext context, {required Widget title, Widget? action}) {
  final pushed = ModalRoute.of(context)?.canPop ?? false;
  return AppBar(
    titleSpacing: pushed ? 0 : PulseLayout.gutter,
    toolbarHeight: 60,
    centerTitle: false,
    titleTextStyle: TextStyle(
      fontSize: 25,
      height: 1.2,
      fontWeight: FontWeight.w700,
      color: PulseColors.inkOf(context),
    ),
    title: title,
    actionsPadding: const EdgeInsetsDirectional.only(end: PulseLayout.gutter),
    actions: action == null ? null : [action],
  );
}

/// 统一状态与分类胶囊徽章（替代各处手写 Container + borderRadius 999）。
class PulseStatusBadge extends StatelessWidget {
  const PulseStatusBadge({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.filled = false,
  });

  final String label;
  final IconData? icon;
  final Color? color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final muted = PulseColors.mutedOf(context);
    final tone = color ?? muted;
    final bg = filled
        ? tone
        : color == null
        ? PulseColors.sunkenOf(context)
        : tone.withValues(alpha: 0.13);
    final fg = filled ? Colors.white : tone;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 12, color: fg), const SizedBox(width: 4)],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

enum PulseNoticeTone { info, warning, error, neutral }

/// 统一内联提示 / 错误 / 隐私说明卡片（支持可选标题与右侧操作按钮）。
class PulseNoticeBanner extends StatelessWidget {
  const PulseNoticeBanner({
    super.key,
    required this.icon,
    required this.message,
    this.title,
    this.tone = PulseNoticeTone.neutral,
    this.actionLabel,
    this.onAction,
    this.onTap,
  });

  final IconData icon;
  final String? title;
  final String message;
  final PulseNoticeTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = PulseColors.isDark(context);
    final (accent, bg) = switch (tone) {
      PulseNoticeTone.info => (
        PulseColors.water,
        PulseColors.water.withValues(alpha: isDark ? 0.16 : 0.08),
      ),
      PulseNoticeTone.warning => (
        PulseColors.dietHeroEnd,
        PulseColors.diet.withValues(alpha: isDark ? 0.16 : 0.09),
      ),
      PulseNoticeTone.error => (
        PulseColors.danger,
        PulseColors.danger.withValues(alpha: isDark ? 0.18 : 0.08),
      ),
      PulseNoticeTone.neutral => (PulseColors.inkOf(context), PulseColors.sunkenOf(context)),
    };

    final bodyColor = tone == PulseNoticeTone.neutral
        ? PulseColors.mutedOf(context)
        : (tone == PulseNoticeTone.error ? PulseColors.danger : PulseColors.inkOf(context));

    return BentoCard(
      color: bg,
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: title != null ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Padding(
            padding: EdgeInsets.only(top: title != null ? 1 : 0),
            child: Icon(icon, size: 19, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: tone == PulseNoticeTone.error
                          ? PulseColors.danger
                          : PulseColors.inkOf(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  message,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.48,
                    color: bodyColor,
                    fontWeight: tone == PulseNoticeTone.error ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: accent,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(48, 40),
              ),
              child: Text(
                actionLabel!,
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 助手首页的可点击指标，分别标出统计周期，不暗示未设置的目标。
class PulseMetricChip extends StatelessWidget {
  const PulseMetricChip({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.unit,
    required this.period,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String label, value, unit, period;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final muted = PulseColors.mutedOf(context);
    return Semantics(
      button: true,
      label: '$period$label，$value $unit',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 9),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    Icon(icon, color: color, size: 16),
                    const SizedBox(width: 4),
                    Text(
                      label,
                      style: TextStyle(color: muted, fontWeight: FontWeight.w600, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 5),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    text: value,
                    children: [
                      if (unit.isNotEmpty)
                        TextSpan(
                          text: ' $unit',
                          style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w500),
                        ),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: PulseColors.inkOf(context),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 1),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(period, style: TextStyle(fontSize: 11.5, color: muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 区块小标题。
class SectionTitle extends StatelessWidget {
  const SectionTitle({super.key, required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 4, right: 4),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: PulseColors.inkOf(context),
            ),
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// 顶部 7 天交互日期条（现代 Figma 健身/健康 App 标志性控件）。
class WeekDayStrip extends StatelessWidget {
  const WeekDayStrip({
    super.key,
    required this.selectedDay,
    required this.onSelectDay,
    this.activeDays = const {},
  });

  final DateTime selectedDay;
  final ValueChanged<DateTime> onSelectDay;

  /// 当日有记录的日期集合（仅比较 year-month-day）。
  final Set<String> activeDays;

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  static String dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final isDark = PulseColors.isDark(context);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < 7; i++)
          Builder(
            builder: (context) {
              final day = monday.add(Duration(days: i));
              final selected =
                  day.year == selectedDay.year &&
                  day.month == selectedDay.month &&
                  day.day == selectedDay.day;
              final isToday = day == today;
              final hasData = activeDays.contains(dayKey(day));

              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelectDay(day),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: selected
                          ? ink
                          : (isToday ? PulseColors.surfaceOf(context) : Colors.transparent),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: selected && !isDark
                          ? [
                              BoxShadow(
                                color: ink.withValues(alpha: 0.18),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : null,
                    ),
                    child: Column(
                      children: [
                        Text(
                          _weekdays[i],
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: selected
                                ? (isDark
                                      ? PulseColors.darkCanvas.withValues(alpha: 0.7)
                                      : Colors.white.withValues(alpha: 0.7))
                                : muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${day.day}',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: selected
                                ? (isDark ? PulseColors.darkCanvas : Colors.white)
                                : ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: hasData
                                ? (selected ? PulseColors.waterLight : PulseColors.water)
                                : Colors.transparent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}

/// 液态波浪渐变喝水主卡片（持续微波动效 + 进度水位缓升 + 一键加量气泡反馈）。
class WaterWaveHeroCard extends StatefulWidget {
  const WaterWaveHeroCard({
    super.key,
    required this.currentMl,
    required this.goalMl,
    required this.onQuickAdd,
    this.onTapGoal,
    this.subtitle,
  });

  final int currentMl;
  final int goalMl;
  final Future<bool> Function(int) onQuickAdd;
  final VoidCallback? onTapGoal;
  final String? subtitle;

  @override
  State<WaterWaveHeroCard> createState() => _WaterWaveHeroCardState();
}

class _WaterWaveHeroCardState extends State<WaterWaveHeroCard> with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;
  int? _lastAddedMl;
  int _pulseSeq = 0;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 4800));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _waveCtrl.stop();
    } else if (_waveCtrl.isDismissed) {
      _waveCtrl.forward();
    }
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  bool _savingWater = false;
  Future<void> _handleQuickAdd(int ml) async {
    if (_savingWater) return;
    _savingWater = true;
    try {
      if (!await widget.onQuickAdd(ml) || !mounted) return;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('饮水保存失败，请重试')));
      }
      return;
    } finally {
      _savingWater = false;
    }
    HapticFeedback.lightImpact();
    if (!MediaQuery.disableAnimationsOf(context)) _waveCtrl.forward(from: 0);
    setState(() {
      _lastAddedMl = ml;
      _pulseSeq++;
    });
    final seq = _pulseSeq;
    Future<void>.delayed(const Duration(milliseconds: 1100), () {
      if (mounted && _pulseSeq == seq) {
        setState(() => _lastAddedMl = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final targetProgress = (widget.goalMl <= 0 ? 0.0 : widget.currentMl / widget.goalMl).clamp(
      0.0,
      1.0,
    );
    final pct = (targetProgress * 100).round();

    final dark = PulseColors.isDark(context);
    final ink = dark ? const Color(0xFFE3F4FF) : const Color(0xFF0F3760);
    final secondary = dark ? const Color(0xFFA6D6F8) : const Color(0xFF28577F);
    final blue = dark ? const Color(0xFF99D8FF) : PulseColors.waterDeep;
    final compact =
        MediaQuery.sizeOf(context).width < 360 || MediaQuery.textScalerOf(context).scale(16) > 20;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF122842), Color(0xFF163858)]
              : const [Color(0xFFE2F3FF), Color(0xFFC6E4FF)],
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(child: CustomPaint(painter: _Pool(_waveCtrl, dark))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Semantics(
                                label: '饮水目标 ${widget.goalMl} 毫升',
                                button: true,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: widget.onTapGoal,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(minHeight: 46),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.flag_rounded, color: blue, size: 18),
                                          const SizedBox(width: 5),
                                          Text(
                                            '${widget.goalMl} ml',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: secondary,
                                            ),
                                          ),
                                          if (widget.onTapGoal != null)
                                            Icon(
                                              Icons.chevron_right_rounded,
                                              size: 18,
                                              color: secondary,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    AnimatedCountText(
                                      value: widget.currentMl.toDouble(),
                                      style: TextStyle(
                                        fontSize: 42,
                                        fontWeight: FontWeight.w800,
                                        height: 1,
                                        color: ink,
                                      ),
                                    ),
                                    Text(
                                      ' ml',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w600,
                                        color: secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              AnimatedSwitcher(
                                duration: PulseMotion.durationOf(context, PulseMotion.fast),
                                child: FittedBox(
                                  key: ValueKey((widget.currentMl, _lastAddedMl)),
                                  fit: BoxFit.scaleDown,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_lastAddedMl != null || targetProgress >= 1)
                                        Icon(Icons.check_circle_rounded, color: blue, size: 17),
                                      if (_lastAddedMl != null || targetProgress >= 1)
                                        const SizedBox(width: 4),
                                      if (_lastAddedMl != null)
                                        Text(
                                          '+$_lastAddedMl ml',
                                          style: TextStyle(
                                            color: blue,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        )
                                      else if (widget.subtitle != null)
                                        Text(
                                          widget.subtitle!,
                                          style: TextStyle(color: secondary, fontSize: 13),
                                        )
                                      else
                                        Text(
                                          targetProgress >= 1
                                              ? '已达标'
                                              : '还差 ${widget.goalMl - widget.currentMl} ml',
                                          style: TextStyle(color: secondary, fontSize: 13),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      RepaintBoundary(
                        child: SizedBox.square(
                          dimension: compact ? 95 : 122,
                          child: TweenAnimationBuilder<double>(
                            duration: PulseMotion.durationOf(
                              context,
                              const Duration(milliseconds: 550),
                            ),
                            tween: Tween<double>(
                              begin: MediaQuery.disableAnimationsOf(context) ? targetProgress : 0,
                              end: targetProgress,
                            ),
                            curve: PulseMotion.smooth,
                            builder: (context, p, child) => CustomPaint(
                              painter: _WaterDial(progress: p, phase: _waveCtrl, dark: dark),
                              child: child,
                            ),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '$pct%',
                                    style: const TextStyle(
                                      color: Color(0xFF0A3766),
                                      fontWeight: FontWeight.w800,
                                      fontSize: 22,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      for (final ml in [200, 300, 500]) ...[
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 48),
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              backgroundColor: dark ? const Color(0xFF203F60) : Colors.white,
                              foregroundColor: blue,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                              ),
                            ),
                            onPressed: () => _handleQuickAdd(ml),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CustomPaint(
                                    size: const Size(16, 20),
                                    painter: _Glass(ml / 500, blue),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '+$ml',
                                    semanticsLabel: '记录 $ml 毫升',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (ml != 500) const SizedBox(width: 10),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 水位和外圈都来自同一个目标比例；禁用动效时保留静态水位。
class _WaterDial extends CustomPainter {
  _WaterDial({required this.progress, required this.phase, required this.dark})
    : super(repaint: phase);
  final double progress;
  final Animation<double> phase;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), r = size.width / 2;
    final ring = Rect.fromCircle(center: center, radius: r - 4);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      ring,
      0,
      2 * math.pi,
      false,
      stroke..color = dark ? const Color(0xFF386288) : const Color(0xFFF7FCFF),
    );
    if (progress > 0) {
      canvas.drawArc(
        ring,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        stroke..color = dark ? PulseColors.waterLight : PulseColors.water,
      );
    }
    final pool = ring.deflate(6);
    canvas.save();
    canvas.clipPath(Path()..addOval(pool));
    canvas.drawColor(const Color(0xFFF3FBFF), BlendMode.srcOver);
    if (progress > 0) {
      final level = pool.bottom - pool.height * progress;
      for (final sign in [-1, 1]) {
        final wave = Path()..moveTo(0, size.height);
        for (double x = 0; x <= size.width + 2; x += 2) {
          final y =
              level +
              math.sin(2 * math.pi * (x / size.width + sign * phase.value) + sign) *
                  math.min(4.0, pool.height * math.min(progress, 1 - progress));
          wave.lineTo(x, y);
        }
        wave.lineTo(size.width, size.height);
        wave.close();
        canvas.drawPath(
          wave,
          Paint()..color = sign < 0 ? const Color(0xFFBBEAFF) : const Color(0xFF74CBFF),
        );
      }
    }
    if (progress > 0 && phase.value > 0 && phase.value < .2) {
      final u = phase.value * 5;
      final brush = Paint()..color = Colors.white.withValues(alpha: .88 * math.sin(math.pi * u));
      for (var i = 0; i < 8; i++) {
        final x = center.dx + r * (.43 + .13 * (i % 3)) * (i.isEven ? 1 : -1);
        final y = pool.bottom - pool.height * u * (.53 + (i % 4) * .14);
        canvas.drawCircle(Offset(x + math.sin(u * 8 + i) * 3, y), 1.7 + (i % 3), brush);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaterDial old) =>
      old.progress != progress || old.dark != dark || old.phase != phase;
}

/// 极简迷你柱状趋势条（用于 Bento 运动/喝水卡片内嵌可视化）。
class MiniBarSparkline extends StatelessWidget {
  const MiniBarSparkline({super.key, required this.values, required this.color, this.height = 28});

  final List<double> values;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final maxVal = values.isEmpty
        ? 1.0
        : values.reduce((a, b) => a > b ? a : b).clamp(1.0, double.infinity);

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: TweenAnimationBuilder<double>(
                duration: PulseMotion.durationOf(context, const Duration(milliseconds: 290)),
                curve: PulseMotion.smooth,
                tween: Tween(
                  begin: 0.0,
                  end: values[i] > 0 ? math.max(6.0, (values[i] / maxVal) * height) : 4.0,
                ),
                builder: (_, amount, _) => CustomPaint(
                  size: Size(double.infinity, height),
                  painter: _MiniBar(
                    amount,
                    values[i] > 0 ? color : Colors.white.withValues(alpha: .23),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniBar extends CustomPainter {
  const _MiniBar(this.height, this.color);
  final double height;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width / 2 - 4, size.height - height, 8, height),
        const Radius.circular(4),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_MiniBar old) => old.height != height || old.color != color;
}

/// 极简迷你折线趋势（用于 Bento 体重卡片内嵌可视化）。
class MiniLineSparkline extends StatelessWidget {
  const MiniLineSparkline({
    super.key,
    required this.values,
    required this.timestamps,
    required this.color,
    this.height = 28,
    this.smooth = false,
  });
  final List<int> timestamps;

  final List<double> values;
  final Color color;
  final double height;
  final bool smooth;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: 1.0),
        duration: PulseMotion.durationOf(context, const Duration(milliseconds: 700)),
        curve: PulseMotion.smooth,
        builder: (_, t, _) => CustomPaint(
          painter: _SparklinePainter(
            values: values,
            timestamps: timestamps,
            color: color,
            progress: t,
            smooth: smooth,
          ),
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({
    required this.values,
    required this.timestamps,
    required this.color,
    required this.progress,
    required this.smooth,
  });
  final List<int> timestamps;

  final List<double> values;
  final Color color;
  final double progress;
  final bool smooth;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) {
      final y = size.height * 0.65;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width * progress, y),
        Paint()
          ..color = color.withValues(alpha: 0.28)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
      return;
    }

    final minV = values.reduce(math.min);
    final maxV = values.reduce(math.max);
    final span = (maxV - minV).abs() < 0.01 ? 1.0 : (maxV - minV);

    final small = smooth && size.height <= 24;
    final path = Path();
    final ms = timestamps.last - timestamps.first;
    Offset? lastPoint;
    for (var i = 0; i < values.length; i++) {
      final f = ms > 0 ? (timestamps[i] - timestamps.first) / ms : i / (values.length - 1);
      final x = f * (size.width - 8) + 4;
      final norm = minV == maxV ? 0.5 : (values[i] - minV) / span;
      final y = size.height - 5 - norm * (size.height - 10);
      if (lastPoint == null) {
        path.moveTo(x, y);
      } else if (smooth) {
        // 横向控制点只落在相邻样本之间，不产生额外的峰值。
        final dx = (x - lastPoint.dx) * 0.38;
        path.cubicTo(lastPoint.dx + dx, lastPoint.dy, x - dx, y, x, y);
      } else {
        path.lineTo(x, y);
      }
      lastPoint = Offset(x, y);
    }

    final fillPath = Path.from(path)
      ..lineTo(lastPoint!.dx, size.height)
      ..lineTo(4, size.height)
      ..close();

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * progress, size.height));
    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0.0)],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = small ? 1.7 : 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();

    if (progress > 0.85) {
      final dotAlpha = ((progress - 0.85) / 0.15).clamp(0.0, 1.0);
      canvas.drawCircle(
        lastPoint,
        small ? 2.4 : 4,
        Paint()..color = Colors.white.withValues(alpha: dotAlpha),
      );
      canvas.drawCircle(
        lastPoint,
        small ? 2.4 : 3.5,
        Paint()
          ..color = color.withValues(alpha: dotAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = small ? 1.6 : 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      !listEquals(oldDelegate.values, values) ||
      !listEquals(oldDelegate.timestamps, timestamps) ||
      oldDelegate.color != color ||
      oldDelegate.smooth != smooth ||
      oldDelegate.progress != progress;
}

/// 滑动胶囊切换条。
class PillSegmentBar<T> extends StatelessWidget {
  const PillSegmentBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<(T value, String label)> items;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final isDark = PulseColors.isDark(context);
    final index = items.indexWhere((item) => item.$1 == selected);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: PulseColors.sunkenOf(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Stack(
        children: [
          if (index >= 0)
            Positioned.fill(
              child: IgnorePointer(
                child: FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 1 / items.length,
                  child: AnimatedSlide(
                    offset: Offset(
                      index.toDouble() * (Directionality.of(context) == TextDirection.rtl ? -1 : 1),
                      0,
                    ),
                    curve: PulseMotion.smooth,
                    duration: PulseMotion.durationOf(context, PulseMotion.fast),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: PulseColors.surfaceOf(context),
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: isDark
                            ? null
                            : const [
                                BoxShadow(
                                  color: Color(0x120f172a),
                                  blurRadius: 6,
                                  offset: Offset(0, 2),
                                ),
                              ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final item in items)
                Expanded(
                  child: Semantics(
                    selected: item.$1 == selected,
                    button: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (selected == item.$1) return;
                        HapticFeedback.selectionClick();
                        onSelected(item.$1);
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              item.$2,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: item.$1 == selected ? FontWeight.w700 : FontWeight.w500,
                                color: item.$1 == selected
                                    ? PulseColors.inkOf(context)
                                    : PulseColors.mutedOf(context),
                              ),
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

/// 极简无边框圆角筛选胶囊条。
class PillFilterStrip<T> extends StatelessWidget {
  const PillFilterStrip({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
  });

  final List<(T value, String label)> items;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final isDark = PulseColors.isDark(context);
    final ink = PulseColors.inkOf(context);
    final surface = PulseColors.surfaceOf(context);
    final muted = PulseColors.mutedOf(context);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            _RevealSelected(
              active: items[i].$1 == selected,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (items[i].$1 == selected) return;
                  HapticFeedback.selectionClick();
                  onSelected(items[i].$1);
                },
                child: AnimatedContainer(
                  duration: PulseMotion.durationOf(context, const Duration(milliseconds: 160)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: items[i].$1 == selected ? ink : surface,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                  child: Text(
                    items[i].$2,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: items[i].$1 == selected
                          ? (isDark ? PulseColors.darkCanvas : Colors.white)
                          : muted,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Reveal the selected chip without scrolling the surrounding vertical page.
class _RevealSelected extends StatefulWidget {
  const _RevealSelected({required this.active, required this.child});
  final bool active;
  final Widget child;
  @override
  State<_RevealSelected> createState() => _RevealSelectedState();
}

class _RevealSelectedState extends State<_RevealSelected> {
  @override
  void initState() {
    super.initState();
    if (widget.active) _reveal(true);
  }

  @override
  void didUpdateWidget(_RevealSelected old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _reveal(false);
  }

  void _reveal(bool jump) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      final scroll = Scrollable.maybeOf(context, axis: Axis.horizontal);
      final child = context.findRenderObject();
      if (child == null || scroll == null || !scroll.position.hasContentDimensions) return;
      scroll.position.ensureVisible(
        child,
        alignment: .5,
        duration: jump ? Duration.zero : PulseMotion.durationOf(context, PulseMotion.fast),
        curve: PulseMotion.smooth,
      );
    });
  }

  @override
  Widget build(BuildContext context) =>
      Semantics(selected: widget.active, button: true, child: widget.child);
}

/// 悬浮胶囊底部导航栏（Bevel / modern iOS 风格）。
class FloatingPillNavBar extends StatelessWidget {
  const FloatingPillNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.destinations,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<(IconData icon, IconData activeIcon, String label)> destinations;

  @override
  Widget build(BuildContext context) {
    final isDark = PulseColors.isDark(context);
    final bg = isDark ? const Color(0xFF1A2233) : Colors.white;
    final canvas = PulseColors.canvasOf(context);
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.subtleOf(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.35, 1.0],
          colors: [canvas.withValues(alpha: 0.0), canvas.withValues(alpha: 0.85), canvas],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Container(
            height: 64,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(32),
              border: isDark ? Border.all(color: PulseColors.darkHairline, width: 0.8) : null,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: isDark ? 0.45 : 0.12),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Row(
              children: [
                for (var i = 0; i < destinations.length; i++)
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (i != selectedIndex) {
                          HapticFeedback.selectionClick();
                        }
                        onSelected(i);
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: PulseMotion.smooth,
                        decoration: BoxDecoration(
                          color: i == selectedIndex
                              ? (isDark ? const Color(0xFF28344E) : ink)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedScale(
                              scale: i == selectedIndex ? 1.12 : 1.0,
                              duration: const Duration(milliseconds: 220),
                              curve: PulseMotion.spring,
                              child: Icon(
                                i == selectedIndex ? destinations[i].$2 : destinations[i].$1,
                                size: 20,
                                color: i == selectedIndex ? Colors.white : muted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              destinations[i].$3,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: i == selectedIndex ? FontWeight.w700 : FontWeight.w500,
                                color: i == selectedIndex ? Colors.white : muted,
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
        ),
      ),
    );
  }
}

/// 单行变形悬浮底座（杜绝「输入栏 + Tab 栏」双胶囊堆叠）：
/// - 主页 `助手` 模式：左侧 `[⊞]` 看板按钮 + 右侧全宽 AI 输入胶囊
/// - 副屏模式：左侧 `[✨]` AI 星球按钮 + 右侧 4 项精简导航胶囊（今日/生活/体征/档案）
class SplitMorphBottomDock extends StatelessWidget {
  const SplitMorphBottomDock({
    super.key,
    required this.isHomeMode,
    required this.selectedTabIndex,
    required this.onSelectTab,
    required this.onToggleHome,
    required this.destinations,
    required this.composer,
    this.hideLeftOnKeyboard = true,
  });

  final bool isHomeMode;

  /// 副屏激活索引（0..destinations.length-1）。
  final int selectedTabIndex;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onToggleHome;
  final List<(IconData icon, IconData activeIcon, String label)> destinations;
  final Widget composer;
  final bool hideLeftOnKeyboard;

  @override
  Widget build(BuildContext context) {
    final isDark = PulseColors.isDark(context);
    final bg = isDark ? const Color(0xFF1A2233) : Colors.white;
    final canvas = PulseColors.canvasOf(context);
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final active = isDark ? const Color(0xffb2d6ff) : PulseColors.waterDeep;
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    final keyboardOpen = keyboardBottom > 0;
    final showLeft = !(isHomeMode && hideLeftOnKeyboard && keyboardOpen);

    final shadow = isDark
        ? null
        : [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.10),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ];

    // Follow the platform inset directly so the input bar doesn't chase the IME.
    return Padding(
      padding: EdgeInsets.only(bottom: keyboardBottom),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: keyboardOpen
              ? null
              : LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0.0, 0.4, 1.0],
                  colors: [canvas.withValues(alpha: 0.0), canvas.withValues(alpha: 0.86), canvas],
                ),
        ),
        child: SafeArea(
          top: false,
          bottom: !keyboardOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(PulseLayout.gutter, 10, PulseLayout.gutter, 12),
            child: SizedBox(
              height: 58,
              child: Row(
                children: [
                  if (showLeft) ...[
                    Semantics(
                      button: true,
                      label: isHomeMode ? '切换到健康记录页面' : '返回 AI 助手',
                      child: Tooltip(
                        message: isHomeMode ? '记录与档案' : 'AI 助手',
                        child: PulsePressable(
                          pressedScale: 0.90,
                          enableHaptics: true,
                          onTap: onToggleHome,
                          child: AnimatedContainer(
                            duration: PulseMotion.durationOf(
                              context,
                              const Duration(milliseconds: 220),
                            ),
                            curve: PulseMotion.smooth,
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isHomeMode ? bg : null,
                              gradient: isHomeMode
                                  ? null
                                  : const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        PulseColors.sleep,
                                        PulseColors.water,
                                        PulseColors.workout,
                                      ],
                                    ),
                              border: (isHomeMode && isDark)
                                  ? Border.all(color: PulseColors.darkHairline, width: 0.8)
                                  : null,
                              boxShadow: isHomeMode
                                  ? shadow
                                  : [
                                      BoxShadow(
                                        color: PulseColors.sleep.withValues(alpha: 0.28),
                                        blurRadius: 16,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                            ),
                            child: AnimatedSwitcher(
                              duration: PulseMotion.durationOf(
                                context,
                                const Duration(milliseconds: 180),
                              ),
                              transitionBuilder: (child, anim) => ScaleTransition(
                                scale: anim,
                                child: FadeTransition(opacity: anim, child: child),
                              ),
                              child: Icon(
                                isHomeMode ? Icons.grid_view_rounded : Icons.auto_awesome_rounded,
                                key: ValueKey(isHomeMode ? 'grid' : 'ai'),
                                size: 24,
                                color: isHomeMode ? ink : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Container(
                      height: 58,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(30),
                        border: isDark
                            ? Border.all(color: PulseColors.darkHairline, width: 0.8)
                            : null,
                        boxShadow: shadow,
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: AnimatedSwitcher(
                        duration: PulseMotion.durationOf(
                          context,
                          const Duration(milliseconds: 180),
                        ),
                        switchInCurve: const Interval(0.45, 1.0, curve: Curves.easeOut),
                        switchOutCurve: const Interval(0.55, 1.0, curve: Curves.easeIn),
                        transitionBuilder: (child, anim) =>
                            FadeTransition(opacity: anim, child: child),
                        child: isHomeMode
                            ? KeyedSubtree(key: const ValueKey('dock_composer'), child: composer)
                            : Padding(
                                key: const ValueKey('dock_tabs'),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    FractionallySizedBox(
                                      alignment: AlignmentDirectional.centerStart,
                                      widthFactor: 1 / destinations.length,
                                      heightFactor: 1,
                                      child: AnimatedSlide(
                                        offset: Offset(
                                          (Directionality.of(context) == TextDirection.rtl
                                                  ? -1.0
                                                  : 1.0) *
                                              selectedTabIndex,
                                          0,
                                        ),
                                        duration: PulseMotion.durationOf(
                                          context,
                                          const Duration(milliseconds: 220),
                                        ),
                                        curve: PulseMotion.smooth,
                                        child: RepaintBoundary(
                                          child: DecoratedBox(
                                            key: const ValueKey('dock_indicator'),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                  ? const Color(0xff263e62)
                                                  : const Color(0xffe1eeff),
                                              borderRadius: BorderRadius.circular(24),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Row(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        for (final (i, destination) in destinations.indexed)
                                          Expanded(
                                            child: Semantics(
                                              selected: i == selectedTabIndex,
                                              button: true,
                                              child: GestureDetector(
                                                behavior: HitTestBehavior.opaque,
                                                onTap: () {
                                                  if (i != selectedTabIndex) {
                                                    HapticFeedback.selectionClick();
                                                  }
                                                  onSelectTab(i);
                                                },
                                                child: Column(
                                                  mainAxisAlignment: MainAxisAlignment.center,
                                                  children: [
                                                    Icon(
                                                      i == selectedTabIndex
                                                          ? destination.$2
                                                          : destination.$1,
                                                      size: 20,
                                                      color: i == selectedTabIndex ? active : muted,
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Flexible(
                                                      child: FittedBox(
                                                        fit: BoxFit.scaleDown,
                                                        child: Text(
                                                          destination.$3,
                                                          maxLines: 1,
                                                          style: TextStyle(
                                                            fontSize: 11.5,
                                                            height: 1.2,
                                                            fontWeight: i == selectedTabIndex
                                                                ? FontWeight.w700
                                                                : FontWeight.w500,
                                                            color: i == selectedTabIndex
                                                                ? active
                                                                : muted,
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
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 统一的圆角底部弹窗容器。
Future<T?> showPulseSheet<T>({required BuildContext context, required WidgetBuilder builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(
        bottom: math.max(MediaQuery.viewInsetsOf(ctx).bottom, MediaQuery.viewPaddingOf(ctx).bottom),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: PulseColors.hairlineOf(ctx),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 6),
          Flexible(child: builder(ctx)),
        ],
      ),
    ),
  );
}

class _Glass extends CustomPainter {
  const _Glass(this.amount, this.color);
  final double amount;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final shape = Path()
      ..moveTo(1, 2)
      ..lineTo(15, 2)
      ..lineTo(13.2, 16.5)
      ..quadraticBezierTo(13, 18, 11.5, 18)
      ..lineTo(4.5, 18)
      ..quadraticBezierTo(3, 18, 2.8, 16.5)
      ..close();
    canvas.save();
    canvas.clipPath(shape);
    final h = 18 - 14 * amount;
    canvas.drawPath(
      Path()
        ..moveTo(0, h)
        ..quadraticBezierTo(5, h - 2, 9, h)
        ..quadraticBezierTo(12, h + 2, 16, h)
        ..lineTo(16, 19)
        ..lineTo(0, 19)
        ..close(),
      Paint()..color = color.withValues(alpha: .47),
    );
    canvas.restore();
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_Glass old) => old.amount != amount || old.color != color;
}

class _Pool extends CustomPainter {
  _Pool(this.motion, this.dark) : super(repaint: motion);
  final Animation<double> motion;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final phase = 2 * math.pi * motion.value;
    final w = size.width, h = size.height;
    for (int j = 0; j < 2; j++) {
      final y = h - 51 - j * 16;
      final dy = math.sin(phase + j * 4) * 12;
      canvas.drawPath(
        Path()
          ..moveTo(0, y + dy)
          ..cubicTo(.33 * w, y - 34 - dy, .52 * w, y + 32 + dy, .79 * w, y - 14)
          ..quadraticBezierTo(.94 * w, y - 32 - dy, w, y - 19 + dy)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close(),
        Paint()
          ..color = (dark ? const Color(0xff269aff) : const Color(0xff51baff)).withValues(
            alpha: .18,
          ),
      );
    }
    for (int i = 0; i < 8; i++) {
      final p = (motion.value + i * .39) % 1;
      final x = w * (.51 + .47 * (i % 4) / 3) + math.sin(phase + i) * 9;
      canvas.drawCircle(
        Offset(x, h * .78 - p * h * .7),
        2.5 + (i % 3) * 1.7,
        Paint()..color = Colors.white.withValues(alpha: math.sin(math.pi * p) * (dark ? .17 : .59)),
      );
    }
  }

  @override
  bool shouldRepaint(_Pool old) => old.dark != dark || old.motion != motion;
}
