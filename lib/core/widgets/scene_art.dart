import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A short, one-shot illustration. Keep labels, values and controls outside the repaint layer.
enum Scene { meal, archive }

class SceneArt extends StatefulWidget {
  const SceneArt(this.scene, {super.key, required this.child, this.compact = false});
  final Scene scene;
  final Widget child;
  final bool compact;
  @override
  State<SceneArt> createState() => _SceneArtState();
}

class _SceneArtState extends State<SceneArt> with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else if (_motion.isDismissed) {
      _motion.forward();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = switch (widget.scene) {
      Scene.meal =>
        dark
            ? const [Color(0xff392920), Color(0xff67331e)]
            : const [Color(0xfffff4dd), Color(0xffffce8e)],
      Scene.archive =>
        dark
            ? const [Color(0xff202b50), Color(0xff354d83)]
            : const [Color(0xffe0efff), Color(0xffaccdff)],
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.compact ? 22 : 24),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.topRight,
            colors: colors,
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Backdrop(widget.scene, _motion, widget.compact, dark),
                  ),
                ),
              ),
            ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _Backdrop extends CustomPainter {
  _Backdrop(this.scene, this.motion, this.compact, this.dark) : super(repaint: motion);
  final Scene scene;
  final Animation<double> motion;
  final bool compact, dark;

  @override
  bool shouldRepaint(_Backdrop old) =>
      old.motion != motion || old.scene != scene || old.compact != compact || old.dark != dark;

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height, t = motion.value;
    final rise = Curves.easeOutCubic.transform((t * 2.2).clamp(0.0, 1.0));
    final drift = math.sin(t * math.pi * 2);
    final brush = Paint();
    void cloud(double x, double y, double scale, Color color) {
      c.save();
      c.translate(x + 9 * (t - 1), y);
      c.scale(scale);
      c.drawPath(
        Path()
          ..moveTo(-46, 0)
          ..quadraticBezierTo(-45, -11, -29, -10)
          ..cubicTo(-22, -32, 5, -36, 14, -16)
          ..quadraticBezierTo(29, -19, 33, -6)
          ..quadraticBezierTo(43, -7, 49, 0)
          ..close(),
        brush..color = color,
      );
      c.restore();
    }

    switch (scene) {
      case Scene.meal:
        final center = Offset(w * .786, h * (compact ? .41 : .36));
        final r = math.min(w * .33, h * .62);
        for (final f in [1.0, .8, .61]) {
          c.drawCircle(
            center,
            r * f * (.94 + .06 * rise),
            brush..color = Color(dark ? 0x11ffbb5f : 0x38fffbe8),
          );
        }
        for (final (x, y, k, angle) in const [
          (.57, .17, .8, -.5),
          (.94, .12, .56, .8),
          (.97, .64, .88, 1.2),
          (.51, .6, .45, -1.2),
        ]) {
          c.save();
          c.translate(w * x, h * y + (1 - rise) * -13 + drift * k * 3);
          c.scale(k * (compact ? .72 : 1));
          c.rotate(angle + .18 * drift);
          c.drawPath(
            Path()
              ..moveTo(0, 0)
              ..quadraticBezierTo(-16, -8, -3, -24)
              ..quadraticBezierTo(12, -12, 0, 0),
            brush..color = const Color(0xff80a73b),
          );
          c.drawPath(
            Path()
              ..moveTo(0, 0)
              ..quadraticBezierTo(-16, -8, -3, -24)
              ..quadraticBezierTo(-6, -9, 0, 0),
            brush..color = const Color(0xffb7cd52),
          );
          c.restore();
        }
      case Scene.archive:
        final shine = Color(dark ? 0x22ffffff : 0x77ffffff);
        cloud(w * .94, h * .31, 1.35, shine);
        cloud(w * .52, h * .49, .65, shine);
        cloud(w * .56, h * .19, .31, shine);
        final plane = Offset(w * (.38 + .246 * rise), h * (.42 - .26 * rise) + 2 * drift);
        final trail = Paint()..color = Colors.white.withValues(alpha: dark ? .56 : .98);
        for (int i = 1; i <= 17; i++) {
          final f = i / 18;
          c.drawCircle(
            plane + Offset(-68 * f, 32 * f * f - 5 * math.sin(f * 4)),
            1.25 - .53 * f,
            trail,
          );
        }
        c.save();
        c.translate(plane.dx, plane.dy);
        c.rotate(-.46 - .14 * drift);
        c.drawPath(
          Path()
            ..moveTo(-15, -12)
            ..lineTo(19, 0)
            ..lineTo(-12, 11)
            ..lineTo(-7, 0)
            ..close(),
          brush..color = Colors.white,
        );
        c.drawPath(
          Path()
            ..moveTo(-7, 0)
            ..lineTo(19, 0)
            ..lineTo(-4, 5)
            ..lineTo(-12, 11)
            ..close(),
          brush..color = const Color(0xff749fe4),
        );
        c.restore();
    }
  }
}

/// Reveals existing content with a clip. The chart is laid out once, at its final size.
class ChartReveal extends StatelessWidget {
  const ChartReveal({super.key, required this.child, this.insets});
  final EdgeInsets? insets;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: still ? Duration.zero : const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      child: Padding(
        padding: insets ?? const EdgeInsets.only(top: 10, right: 18, bottom: 1),
        child: RepaintBoundary(child: child),
      ),
      builder: (_, v, chart) => ClipRect(
        clipBehavior: v == 1 ? Clip.none : Clip.hardEdge,
        clipper: _Window(v),
        child: chart,
      ),
    );
  }
}

class _Window extends CustomClipper<Rect> {
  const _Window(this.fraction);
  final double fraction;
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);
  @override
  bool shouldReclip(_Window old) => old.fraction != fraction;
}
