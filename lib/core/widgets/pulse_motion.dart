import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// 全局动效节奏与曲线规范。
abstract final class PulseMotion {
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration normal = Duration(milliseconds: 300);
  static const Duration slow = Duration(milliseconds: 480);

  static const Curve smooth = Curves.easeOutCubic;
  static const Curve snappy = Curves.fastOutSlowIn;
  static const Curve spring = Curves.easeOutBack;

  static Duration durationOf(BuildContext context, Duration base) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : base;
}

/// 轻微按压回弹缩放容器（Apple Health / Bevel 手感）。
class PulsePressable extends StatefulWidget {
  const PulsePressable({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.968,
    this.enableHaptics = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;
  final bool enableHaptics;

  @override
  State<PulsePressable> createState() => _PulsePressableState();
}

class _PulsePressableState extends State<PulsePressable> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: () {
        if (widget.enableHaptics) {
          HapticFeedback.lightImpact();
        }
        widget.onTap?.call();
      },
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: PulseMotion.durationOf(context, const Duration(milliseconds: 120)),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// 平滑滚动数字计数器（tabularFigures 防宽度抖动）。
class AnimatedCountText extends StatelessWidget {
  const AnimatedCountText({
    super.key,
    required this.value,
    this.fractionDigits = 0,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.duration = const Duration(milliseconds: 520),
  });

  final double value;
  final int fractionDigits;
  final String prefix;
  final String suffix;
  final TextStyle? style;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = (style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: PulseMotion.durationOf(context, duration),
      curve: PulseMotion.smooth,
      builder: (_, v, _) =>
          Text('$prefix${v.toStringAsFixed(fractionDigits)}$suffix', style: effectiveStyle),
    );
  }
}

/// 动画圆环进度条（带圆头线帽与底轨）。
class AnimatedProgressRing extends StatelessWidget {
  const AnimatedProgressRing({
    super.key,
    required this.progress,
    this.size = 56,
    this.strokeWidth = 6,
    this.color = Colors.white,
    this.trackColor,
    this.center,
    this.duration = const Duration(milliseconds: 620),
  });

  final double progress;
  final double size;
  final double strokeWidth;
  final Color color;
  final Color? trackColor;
  final Widget? center;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    final track = trackColor ?? color.withValues(alpha: 0.22);

    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: clamped),
        duration: PulseMotion.durationOf(context, duration),
        curve: PulseMotion.smooth,
        builder: (_, v, child) => Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: Size.square(size),
              painter: _RingPainter(
                progress: v,
                strokeWidth: strokeWidth,
                color: color,
                trackColor: track,
              ),
            ),
            ?child,
          ],
        ),
        child: center,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.strokeWidth,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final double strokeWidth;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    if (progress <= 0.001) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// 平滑填充的圆角进度条。
class AnimatedLinearBar extends StatelessWidget {
  const AnimatedLinearBar({
    super.key,
    required this.value,
    required this.color,
    this.backgroundColor,
    this.height = 7,
    this.duration = const Duration(milliseconds: 520),
  });

  final double value;
  final Color color;
  final Color? backgroundColor;
  final double height;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final track = backgroundColor ?? PulseColors.sunkenOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: height,
        width: double.infinity,
        color: track,
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: value.clamp(0.0, 1.0)),
          duration: PulseMotion.durationOf(context, duration),
          curve: PulseMotion.smooth,
          builder: (_, v, _) => FractionallySizedBox(
            widthFactor: v,
            child: Container(
              height: height,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
            ),
          ),
        ),
      ),
    );
  }
}

/// 错峰淡入微上浮动画（用于页面首屏卡片依次入场）。
class StaggeredReveal extends StatefulWidget {
  const StaggeredReveal({
    super.key,
    required this.child,
    this.index = 0,
    this.offsetY = 14,
    this.duration = const Duration(milliseconds: 380),
    this.stepDelay = const Duration(milliseconds: 55),
  });

  final Widget child;
  final int index;
  final double offsetY;
  final Duration duration;
  final Duration stepDelay;

  @override
  State<StaggeredReveal> createState() => _StaggeredRevealState();
}

class _StaggeredRevealState extends State<StaggeredReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    final curved = CurvedAnimation(parent: _controller, curve: PulseMotion.smooth);
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: Offset(0, widget.offsetY / 100),
      end: Offset.zero,
    ).animate(curved);

    final delay = widget.stepDelay * widget.index;
    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      Future<void>.delayed(delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

/// 带淡入与微上移过渡的保活 Tab 容器（闲置页自动 Offstage，零额外 GPU 合成开销）。
class AnimatedTabStack extends StatefulWidget {
  const AnimatedTabStack({super.key, required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<AnimatedTabStack> createState() => _AnimatedTabStackState();
}

class _AnimatedTabStackState extends State<AnimatedTabStack> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late int _currentIndex;
  final _visited = <int>{};

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.index;
    _visited.add(_currentIndex);
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1.0,
    );
  }

  @override
  void didUpdateWidget(covariant AnimatedTabStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _currentIndex = widget.index;
      _visited.add(_currentIndex);
      if (MediaQuery.disableAnimationsOf(context)) {
        _ctrl.value = 1.0;
      } else {
        _ctrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = _ctrl.drive(CurveTween(curve: PulseMotion.smooth));
    final fade = Tween<double>(begin: .78, end: 1).animate(curved);
    final position = Tween(begin: const Offset(0, .009), end: Offset.zero).animate(curved);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          if (!_visited.contains(i))
            const SizedBox.shrink()
          else
            Offstage(
              offstage: i != _currentIndex,
              child: TickerMode(
                enabled: i == _currentIndex,
                child: FadeTransition(
                  opacity: i == _currentIndex ? fade : kAlwaysCompleteAnimation,
                  child: SlideTransition(
                    position: i == _currentIndex
                        ? position
                        : const AlwaysStoppedAnimation<Offset>(Offset.zero),
                    child: RepaintBoundary(child: widget.children[i]),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

/// 现代感页面推入转场（轻盈右滑入 + 柔淡入）。
class PulsePageRoute<T> extends PageRouteBuilder<T> {
  PulsePageRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: const Duration(milliseconds: 300),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (context, animation, secondaryAnimation) => builder(context),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          if (MediaQuery.disableAnimationsOf(context)) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: PulseMotion.smooth,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: Tween<double>(begin: 0.4, end: 1.0).animate(curved),
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.08, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      );
}

/// 复用型渐变主题 Hero 卡（带柔光装饰球、胶囊标签、右侧可选圆环/徽章）。
class GradientHeroCard extends StatelessWidget {
  const GradientHeroCard({
    super.key,
    required this.badgeIcon,
    required this.badgeLabel,
    required this.startColor,
    required this.endColor,
    required this.headline,
    this.subtitle,
    this.trailing,
    this.bottom,
    this.topTrailing,
  });

  final IconData badgeIcon;
  final String badgeLabel;
  final Color startColor;
  final Color endColor;
  final Widget headline;
  final String? subtitle;
  final Widget? trailing;
  final Widget? bottom;
  final Widget? topTrailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [startColor, endColor],
        ),
        boxShadow: [
          BoxShadow(
            color: startColor.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // 柔和装饰光晕球
          Positioned(
            right: -36,
            top: -42,
            child: IgnorePointer(
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
              ),
            ),
          ),
          Positioned(
            left: -24,
            bottom: -48,
            child: IgnorePointer(
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(badgeIcon, size: 14, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            badgeLabel,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    ?topTrailing,
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          headline,
                          if (subtitle != null) ...[
                            const SizedBox(height: 5),
                            Text(
                              subtitle!,
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.white.withValues(alpha: 0.88),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (trailing != null) ...[const SizedBox(width: 12), trailing!],
                  ],
                ),
                if (bottom != null) ...[const SizedBox(height: 14), bottom!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 统一空状态卡片（柔光圆底图标 + 标题 + 引导 + 可选按钮）。

class PulseEmptyState extends StatelessWidget {
  const PulseEmptyState({
    super.key,
    required this.icon,
    required this.accentColor,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final Color accentColor;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RecordIllustration(icon: icon, color: accentColor),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 5),
            Text(
              subtitle!,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: PulseColors.mutedOf(context)),
            ),
          ],
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}

/// 层叠记录卡。仅用主题色与矢量图标，不在空白页绘制模拟数据。
class _RecordIllustration extends StatelessWidget {
  const _RecordIllustration({required this.icon, required this.color});
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final paper = PulseColors.surfaceOf(context);
    final accent = Color.lerp(
      color,
      PulseColors.inkOf(context),
      PulseColors.isDark(context) ? .42 : .12,
    )!;
    return ExcludeSemantics(
      child: SizedBox(
        width: 104,
        height: 74,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Transform.translate(
              offset: const Offset(-9, -3),
              child: Transform.rotate(
                angle: -.19,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(accent.withValues(alpha: .25), paper),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const SizedBox(width: 64, height: 52),
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(7, 3),
              child: Transform.rotate(
                angle: .09,
                child: Container(
                  width: 68,
                  height: 54,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: paper,
                    boxShadow: [
                      BoxShadow(
                        color: color.withValues(alpha: .13),
                        offset: const Offset(0, 5),
                        blurRadius: 12,
                      ),
                    ],
                  ),
                  child: Icon(icon, color: accent, size: 29),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 轻量化动态记录行组件（支持左滑删除与柔和背景提示）。
class RecordListTile extends StatelessWidget {
  const RecordListTile({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.titleMaxLines = 1,
    this.trailing,
    this.onTap,
    this.onDelete,
    this.dismissKey,
    this.onDismissed,
  });

  final Widget leading;
  final String title;
  final int titleMaxLines;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  /// 提供 [dismissKey] 与 [onDismissed] 后自动启用丝滑左滑删除。
  final Key? dismissKey;
  final VoidCallback? onDismissed;

  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);

    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: titleMaxLines,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (onDelete != null && onDismissed == null)
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 19,
                color: PulseColors.subtleOf(context),
              ),
              onPressed: onDelete,
            ),
        ],
      ),
    );

    final content = onTap == null ? row : InkWell(onTap: onTap, child: row);
    if (dismissKey == null || onDismissed == null) return content;

    return Dismissible(
      key: dismissKey!,
      direction: DismissDirection.endToStart,
      onDismissed: (_) {
        HapticFeedback.mediumImpact();
        onDismissed!();
      },
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: PulseColors.vitals,
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
            SizedBox(width: 4),
            Text(
              '删除',
              style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      child: content,
    );
  }
}

/// 底部悬浮胶囊 Undo 提示条。
void showUndoSnackBar(
  BuildContext context, {
  required String message,
  required VoidCallback onUndo,
}) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 102),
      duration: const Duration(seconds: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      content: Text(message),
      action: SnackBarAction(label: '撤销', textColor: const Color(0xFF38BDF8), onPressed: onUndo),
    ),
  );
}

/// 动画睡眠分期横条（从左展开过渡，杜绝高度塌陷）。
class AnimatedSleepStageBar extends StatelessWidget {
  const AnimatedSleepStageBar({
    super.key,
    required this.deepMinutes,
    required this.lightMinutes,
    required this.remMinutes,
    required this.awakeMinutes,
    this.fallbackProgress = 0,
    this.height = 7,
  });

  final int deepMinutes;
  final int lightMinutes;
  final int remMinutes;
  final int awakeMinutes;
  final double fallbackProgress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final hasStages = deepMinutes + lightMinutes + remMinutes > 0;
    if (!hasStages) {
      return AnimatedLinearBar(value: fallbackProgress, color: PulseColors.sleep, height: height);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.25, end: 1.0),
        duration: PulseMotion.durationOf(context, const Duration(milliseconds: 520)),
        curve: PulseMotion.smooth,
        builder: (_, factor, child) => Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(widthFactor: factor, child: child),
        ),
        child: SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (deepMinutes > 0)
                Expanded(
                  flex: deepMinutes,
                  child: const ColoredBox(color: Color(0xFF5145B7)),
                ),
              if (lightMinutes > 0)
                Expanded(
                  flex: lightMinutes,
                  child: const ColoredBox(color: Color(0xFF8175EA)),
                ),
              if (remMinutes > 0)
                Expanded(
                  flex: remMinutes,
                  child: const ColoredBox(color: Color(0xFFA5B4FC)),
                ),
              if (awakeMinutes > 0)
                Expanded(
                  flex: awakeMinutes,
                  child: const ColoredBox(color: Color(0xFFF4B267)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// All recording actions share the same touch target, including dated backfills.
class PulseAddButton extends StatelessWidget {
  const PulseAddButton({super.key, required this.label, required this.onPressed, this.accent});
  final Color? accent;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final dark = PulseColors.isDark(context);
    final base = accent ?? PulseColors.waterDeep;
    final ink = dark ? Color.lerp(base, Colors.white, .65)! : base;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: Color.alphaBlend(
          ink.withValues(alpha: dark ? .16 : .10),
          PulseColors.canvasOf(context),
        ),
        minimumSize: const Size(48, 36),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        textStyle: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600),
      ),
      onPressed: onPressed,
      icon: const Icon(Icons.add_rounded, size: 18),
      label: Text(label),
    );
  }
}
