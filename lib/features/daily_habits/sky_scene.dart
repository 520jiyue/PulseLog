import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Layered sky painted independently from the chart. One finite motion per visit.
class SkyScene extends StatefulWidget {
  const SkyScene({super.key, required this.night, required this.child, this.compact = false});
  final bool night;
  final Widget child;
  final bool compact;
  @override
  State<SkyScene> createState() => _SkySceneState();
}

class _SkySceneState extends State<SkyScene> with SingleTickerProviderStateMixin {
  // The foreground settles before the stars, clouds and birds finish moving.
  final _rise = ValueNotifier<double>(0);
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3800),
  )..addListener(_updateRise);

  void _updateRise() {
    _rise.value = Curves.easeOutCubic.transform((_motion.value * 3.6).clamp(0.0, 1.0));
  }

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
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: ColoredBox(
        color: widget.night ? const Color(0xff211e54) : const Color(0xff064c47),
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: widget.compact ? 103 : 154,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(child: CustomPaint(painter: _Sky(_motion, widget.night))),
                  RepaintBoundary(child: CustomPaint(painter: _Landscape(_rise, widget.night))),
                ],
              ),
            ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _Sky extends CustomPainter {
  _Sky(this.motion, this.night) : super(repaint: motion);
  final Animation<double> motion;
  final bool night;
  @override
  bool shouldRepaint(_Sky old) => old.night != night || old.motion != motion;

  static final _disk = Rect.fromCircle(center: Offset.zero, radius: 1);
  static final _sun = Path()..addOval(_disk);
  static final _moon = Path.combine(
    PathOperation.difference,
    _sun,
    Path()..addOval(Rect.fromCircle(center: const Offset(.44, -.38), radius: .92)),
  );
  static final _orbPaint = Paint()
    ..shader = const LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [Color(0xfffffff5), Color(0xffffe69d)],
    ).createShader(_disk);
  static final _mist = Path()
    ..moveTo(-42, 0)
    ..quadraticBezierTo(-39, -7, -26, -6)
    ..cubicTo(-24, -17, -13, -17, -9, -15)
    ..cubicTo(-5, -34, 26, -30, 26, -10)
    ..quadraticBezierTo(39, -10, 42, 0)
    ..close();
  static final _star = Path()
    ..moveTo(0, -1.45)
    ..quadraticBezierTo(0, 0, 1, 0)
    ..quadraticBezierTo(0, 0, 0, 1.45)
    ..quadraticBezierTo(0, 0, -1, 0)
    ..quadraticBezierTo(0, 0, 0, -1.45);

  static final _stars = _starField();
  static List<(double, double, double, int)> _starField() {
    final random = math.Random(21);
    final stars = <(double, double, double, int)>[];
    for (var i = 0; i < 48; i++) {
      final x = random.nextDouble(), y = random.nextDouble() * 100 + 4;
      if (x < .49 && y < 93) continue;
      stars.add((x, y, .4 + random.nextDouble() * .85, i));
    }
    return stars;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // The artwork uses a 154-unit coordinate system, including on the overview tiles.
    final scale = size.height / 154;
    canvas.save();
    canvas.scale(scale);
    size = Size(size.width / scale, 154);
    final w = size.width, h = size.height;
    final t = motion.value;
    final intro = Curves.easeOutCubic.transform((t * 3.6).clamp(0.0, 1.0));
    final sky = Offset.zero & size;
    canvas.drawRect(
      sky,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: night
              ? const [Color(0xff19184e), Color(0xff443987), Color(0xff9681e6)]
              : const [Color(0xff053f47), Color(0xff0b7464), Color(0xff86d6a0)],
        ).createShader(sky),
    );
    final r = math.min(w * .081, 31.0);
    final sun = Offset(w * .793, h * .364 + 17 * (1 - intro) - 2 * math.sin(2 * math.pi * t));
    const cream = Color(0xffffefbf);
    final halo = Rect.fromCircle(center: sun, radius: r * 3.7);
    canvas.drawRect(
      halo,
      Paint()
        ..shader = RadialGradient(
          colors: night
              ? const [Color(0x63ffe3b3), Color(0x268c83ff), Color(0x00988aff)]
              : const [Color(0x98fff2af), Color(0x4095f7a8), Color(0x0093ffbc)],
          stops: const [0, .55, 1],
        ).createShader(halo),
    );
    if (night) {
      final starPaint = Paint();
      for (final (x, y, radius, i) in _stars) {
        final a = (.53 + .34 * math.sin(i + t * 9)) * intro;
        canvas.drawCircle(
          Offset(x * w, y),
          radius,
          starPaint..color = Colors.white.withValues(alpha: a),
        );
      }
      starPaint.color = cream;
      for (final (x, y, s) in const [
        (.57, 29.0, 3.1),
        (.69, 16.0, 1.8),
        (.91, 32.0, 4.0),
        (.651, 65.0, 2.5),
        (.864, 59.0, 2.9),
        (.49, 17.0, 1.6),
      ]) {
        final radius = s * (1 + .26 * math.sin(x * 20 + 12 * t)) * intro;
        if (radius <= 0) continue;
        canvas.save();
        canvas.translate(x * w, y);
        canvas.scale(radius);
        canvas.drawPath(_star, starPaint);
        canvas.restore();
      }
      final flight = ((t - .19) * 3.0).clamp(0.0, 1.0);
      if (flight > 0 && flight < 1) {
        final head = Offset(w * (.72 - .28 * flight), 7 + 56 * flight);
        final tail = head + const Offset(40, -23);
        canvas.drawLine(
          tail,
          head,
          Paint()
            ..strokeWidth = 1.5
            ..shader = LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                const Color(0x00ffffff),
                Colors.white.withValues(alpha: math.sin(flight * math.pi)),
              ],
            ).createShader(Rect.fromPoints(tail, head)),
        );
      }
    }
    canvas.save();
    canvas.translate(sun.dx, sun.dy);
    canvas.scale(r);
    canvas.drawPath(night ? _moon : _sun, _orbPaint);
    canvas.restore();

    void mist(double x, double y, double k) {
      final a = Offset(x * w + 9 * (t - .5), y);
      canvas.save();
      canvas.translate(a.dx, a.dy);
      canvas.scale(k, k * .72);
      canvas.drawPath(_mist, Paint()..color = Colors.white.withValues(alpha: night ? .13 : .26));
      canvas.restore();
    }

    mist(.946, 70, .96);
    mist(.57, 86, .61);
    if (!night) {
      for (int i = 0; i < 3; i++) {
        final x = w * .53 + i * 15 + 12 * t, y = 49 - i * 6 + math.sin(t * 5 + i) * 4;
        canvas.drawPath(
          Path()
            ..moveTo(x - 5, y - 2)
            ..quadraticBezierTo(x - 1, y - 2, x, y + 1)
            ..quadraticBezierTo(x + 2, y - 2, x + 5, y - 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..strokeCap = StrokeCap.round
            ..color = cream,
        );
      }
    }
    canvas.restore();
  }
}

class _Landscape extends CustomPainter {
  _Landscape(this.rise, this.night) : super(repaint: rise);
  final ValueNotifier<double> rise;
  final bool night;

  @override
  bool shouldRepaint(_Landscape old) => old.rise != rise || old.night != night;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / 154;
    if (scale <= 0) return;
    final w = size.width / scale, h = 154.0;
    final base = night ? const Color(0xff211e54) : const Color(0xff064c47);
    final intro = rise.value;
    canvas.save();
    canvas.scale(scale);

    void ridge(List<double> y, Color color, double shift) {
      final delta = w / (y.length - 1);
      final path = Path()
        ..moveTo(-5, h)
        ..lineTo(-5, y[0] + shift);
      for (int i = 1; i < y.length; i++) {
        path.cubicTo(
          (i - .6) * delta,
          y[i - 1] + shift,
          (i - .35) * delta,
          y[i] + shift,
          i * delta,
          y[i] + shift,
        );
      }
      path.lineTo(w, h);
      path.close();
      canvas.drawPath(path, Paint()..color = color);
    }

    ridge(
      [109, 104, 113, 95, 106, 74, 99, 76, 88],
      night ? const Color(0xff766ac6) : const Color(0xff63b791),
      6 * (1 - intro),
    );
    ridge(
      [108, 111, 117, 109, 117, 97, 106, 83],
      night ? const Color(0xff554ca5) : const Color(0xff328a76),
      10 * (1 - intro),
    );
    ridge(
      [104, 114, 124, 116, 107, 115, 99],
      night ? const Color(0xff393182) : const Color(0xff12645a),
      12 * (1 - intro),
    );
    canvas.save();
    canvas.translate(0, 13 * (1 - intro));
    if (_cachedWidth != w) {
      _cachedWidth = w;
      _forest = _buildForest(w);
    }
    canvas.drawPath(_forest, Paint()..color = base);
    canvas.restore();
    ridge([106, 120, 128, 132, 126, 118, 107], base, 11 * (1 - intro));
    canvas.drawRect(Rect.fromLTWH(0, h - 2, w, 2), Paint()..color = base);
    canvas.restore();
  }

  double? _cachedWidth;
  late Path _forest;

  Path _buildForest(double w) {
    final forest = Path();
    final trees = math.Random(48);
    for (int i = 0; i < 50; i++) {
      final x = i / 49, edge = math.pow((x - .5).abs() * 2, 3).toDouble();
      final y = 132 - 21 * edge;
      final height = 5 + trees.nextDouble() * (6 + (x < .5 ? 23 : 42) * edge);
      final cx = x * w;
      forest.addRect(
        Rect.fromLTWH(cx - height * .025, y - height * .56, height * .05, height * .62),
      );
      for (int j = 0; j < 3; j++) {
        final top = y + height * (-1 + j * .185), half = height * (.127 + .033 * j);
        forest
          ..moveTo(cx, top)
          ..lineTo(cx + half, top + height * .47)
          ..lineTo(cx - half, top + height * .47)
          ..close();
      }
    }
    return forest;
  }
}
