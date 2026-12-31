import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/widgets/pulse_motion.dart';
import 'vital_models.dart';

/// Illustration and readout have separate repaint layers. Only the needle moves
/// while the user is inspecting measurements.
class VitalScene extends StatelessWidget {
  const VitalScene({
    super.key,
    required this.metric,
    this.kg,
    this.compact = false,
    required this.child,
  });
  final VitalMetricKind metric;
  final double? kg;
  final bool compact;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const porcelain = Color(0xfffff3e9);
    final isScale = metric == VitalMetricKind.weight;
    return ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 22 : 24),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
            colors: [Color(0xff681737), Color(0xffa22c51), Color(0xffec766f)],
            stops: [0, .55, 1],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(child: CustomPaint(painter: _Halo(compact))),
                ),
              ),
            ),
            child,
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Align(
                    alignment: Alignment(compact ? .92 : .87, compact ? -.43 : 0),
                    child: FractionallySizedBox(
                      widthFactor: compact ? .36 : .33,
                      child: Center(
                        heightFactor: 1,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: compact ? 72 : 116,
                            maxHeight: compact ? 72 : 116,
                          ),
                          child: AspectRatio(
                            aspectRatio: 1,
                            child: TweenAnimationBuilder<double>(
                              duration: PulseMotion.durationOf(
                                context,
                                const Duration(milliseconds: 480),
                              ),
                              curve: Curves.easeOutCubic,
                              tween: Tween(begin: 0.0, end: 1.0),
                              builder: (_, t, art) => Transform.translate(
                                offset: Offset(0, (1 - t) * 8),
                                child: Transform.rotate(
                                  angle: isScale ? -.105 - (1 - t) * .12 : 0,
                                  child: Transform.scale(scale: .85 + .15 * t, child: art),
                                ),
                              ),
                              child: isScale
                                  ? ScaleFace(kg: kg)
                                  : Center(
                                      child: FractionallySizedBox(
                                        widthFactor: .83,
                                        heightFactor: .83,
                                        child: FittedBox(
                                          child: Icon(metric.icon, color: porcelain),
                                        ),
                                      ),
                                    ),
                            ),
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
      ),
    );
  }
}

class _Halo extends CustomPainter {
  const _Halo(this.compact);
  final bool compact;
  @override
  bool shouldRepaint(_Halo old) => old.compact != compact;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final center = Offset(w * (compact ? .80 : .78), h * (compact ? .36 : .5));
    final r = math.min(w * (compact ? .25 : .2), h * .56);
    final glow = Rect.fromCircle(center: center, radius: r * 1.75);
    canvas.drawRect(
      glow,
      Paint()
        ..shader = const RadialGradient(colors: [Color(0x90ffc694), Color(0x00ff9d95)])
            .createShader(glow),
    );
    final tick = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4;
    for (var i = 0; i < 60; i++) {
      final a = i * math.pi / 30;
      final direction = Offset(math.cos(a), math.sin(a));
      final alpha = math.max(0.0, 1 + (direction.dx * .55)) * (compact ? .15 : .24);
      canvas.drawLine(
        center + direction * r,
        center + direction * (r + (i % 5 == 0 ? 8 : 3)),
        tick..color = Colors.white.withValues(alpha: alpha),
      );
    }
  }
}

class ScaleFace extends StatelessWidget {
  const ScaleFace({super.key, required this.kg});
  final double? kg;
  @override
  Widget build(BuildContext context) {
    final value = kg;
    return Stack(
      fit: StackFit.expand,
      children: [
        const RepaintBoundary(child: CustomPaint(painter: _ScaleBody())),
        if (value != null && value.isFinite && value > 0)
          TweenAnimationBuilder<double>(
            duration: PulseMotion.durationOf(context, const Duration(milliseconds: 360)),
            curve: Curves.easeOutCubic,
            tween: Tween(begin: 0.0, end: value),
            builder: (_, v, _) => RepaintBoundary(
              child: CustomPaint(painter: _Pointer(v, math.max(150.0, (value / 50).ceil() * 50.0))),
            ),
          ),
      ],
    );
  }
}

class _ScaleBody extends CustomPainter {
  const _ScaleBody();
  @override
  bool shouldRepaint(_ScaleBody old) => false;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.scale(size.shortestSide / 100);
    final brush = Paint();
    RRect shape(double x, double y, double w, double h, double r) =>
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));
    void enamel(
      RRect box,
      List<Color> colors, {
      Alignment from = Alignment.topLeft,
      Alignment to = Alignment.bottomRight,
    }) {
      c.drawRRect(
        box,
        brush
          ..shader = LinearGradient(
            begin: from,
            end: to,
            colors: colors,
          ).createShader(box.outerRect),
      );
      brush.shader = null;
    }

    final body = shape(6, 5, 88, 85, 19);
    c.drawShadow(
      Path()..addRRect(body.shift(const Offset(0, 4))),
      const Color(0xff4d0929),
      9,
      false,
    );
    enamel(shape(6, 10, 88, 85, 19), const [
      Color(0xffdca893),
      Color(0xffa9626a),
      Color(0xffe3af9e),
    ]);
    enamel(body, const [Color(0xffffffff), Color(0xfffff2dd), Color(0xfff2bbaf)]);
    c.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = const Color(0xfffffbf1),
    );
    for (final x in [14.0, 66.0]) {
      final pad = shape(x, 46, 20, 36, 10);
      enamel(pad, const [Color(0xffd9a5a0), Color(0xfff5d1be), Color(0xffffece1)]);
      for (var i = 0; i < 4; i++) {
        c.drawLine(
          Offset(x + 5, 57 + i * 4.6),
          Offset(x + 15, 57 + i * 4.6),
          Paint()
            ..strokeWidth = 1.4
            ..strokeCap = StrokeCap.round
            ..color = const Color(0x71ffffff),
        );
      }
    }
    const pivot = Offset(50, 40);
    final dial = Path()
      ..moveTo(27, 42)
      ..quadraticBezierTo(21, 42, 21, 36)
      ..cubicTo(21, 3, 79, 3, 79, 36)
      ..quadraticBezierTo(79, 42, 73, 42)
      ..close();
    c.drawPath(
      dial,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xffddb49b),
    );
    c.drawPath(dial, brush..color = const Color(0xff392a42));
    final tick = Paint()..strokeCap = StrokeCap.round;
    for (int i = 0; i <= 30; i++) {
      final direction = Offset.fromDirection(-math.pi * .9 + i * math.pi * .8 / 30);
      final major = i % 5 == 0;
      c.drawLine(
        pivot + direction * (major ? 17.0 : 20.0),
        pivot + direction * 22,
        tick
          ..strokeWidth = major ? 1.7 : .85
          ..color = major ? const Color(0xffffefd1) : const Color(0xffc1acb5),
      );
    }
    c.drawPath(
      Path()
        ..moveTo(50, 67)
        ..cubicTo(32, 55, 45, 49, 50, 55)
        ..cubicTo(55, 49, 68, 55, 50, 67),
      brush..color = const Color(0xffcf5062),
    );
    c.restore();
  }
}

class _Pointer extends CustomPainter {
  const _Pointer(this.kg, this.dialMax);
  final double kg, dialMax;
  @override
  bool shouldRepaint(_Pointer old) => old.kg != kg || old.dialMax != dialMax;
  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.scale(s.shortestSide / 100);
    c.translate(50, 40);
    c.rotate((kg / dialMax - .5) * math.pi * .8);
    c.drawPath(
      Path()
        ..moveTo(-2.6, 0)
        ..lineTo(0, -21.5)
        ..lineTo(2.6, 0)
        ..close(),
      Paint()..color = const Color(0xffff775e),
    );
    c.drawCircle(Offset.zero, 3.5, Paint()..color = const Color(0xffffb893));
    c.drawCircle(Offset.zero, 1.8, Paint()..color = const Color(0xffa93448));
    c.restore();
  }
}
