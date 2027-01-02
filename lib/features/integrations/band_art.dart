import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/widgets/pulse_ui.dart';

/// 装饰表盘只绘制图形，避免把虚构的读数放在设备上。
class BandArt extends StatelessWidget {
  const BandArt({super.key, required this.color, this.size = 100});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: PulseMotion.durationOf(context, const Duration(milliseconds: 780)),
        curve: PulseMotion.smooth,
        builder: (_, value, _) =>
            CustomPaint(size: Size.square(size), painter: _BandPainter(color, value)),
      ),
    ),
  );
}

class _BandPainter extends CustomPainter {
  const _BandPainter(this.color, this.progress);
  final Color color;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 112);
    const center = Offset(56, 56);
    final paint = Paint();
    for (final r in [45.0, 54.0]) {
      canvas.drawCircle(
        center,
        r,
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..color = color.withValues(alpha: .18),
      );
    }
    canvas.drawCircle(
      const Offset(13, 44),
      3,
      paint
        ..style = PaintingStyle.fill
        ..color = color,
    );
    canvas.drawCircle(const Offset(96, 91), 2.5, paint..color = const Color(0xff28bda4));
    canvas.translate(56, 56);
    canvas.rotate(.30 * progress);
    void rounded(Rect rect, double radius, List<Color> colors) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          ).createShader(rect),
      );
    }

    const black = Color(0xff101427);
    const white = Color(0xffffffff);
    final strap = Rect.fromCenter(center: Offset.zero, width: 34, height: 105);
    rounded(strap, 11, [Color.lerp(white, color, .55)!, color, Color.lerp(color, black, .24)!]);
    for (final y in [43.0, 49.0]) {
      canvas.drawCircle(Offset(0, y), 1.6, paint..color = black.withValues(alpha: .35));
    }
    final rim = Rect.fromCenter(center: Offset.zero, width: 54, height: 76);
    canvas.drawShadow(
      Path()..addRRect(RRect.fromRectAndRadius(rim, const Radius.circular(23))),
      black,
      6,
      false,
    );
    rounded(rim, 23, const [white, Color(0xff858895), Color(0xffe2e5ec), Color(0xff737888)]);
    rounded(rim.deflate(2.4), 21, const [Color(0xff363950), black, Color(0xff202338)]);
    for (final (i, c) in [
      const Color(0xffff7455),
      const Color(0xff48e7bd),
      const Color(0xff8bb5ff),
    ].indexed) {
      final bounds = Rect.fromCircle(center: const Offset(0, -7), radius: 17 - i * 5);
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(bounds.center, bounds.width / 2, ring..color = c.withValues(alpha: .16));
      canvas.drawArc(bounds, -math.pi / 2, progress * (5.2 - i * .9), false, ring..color = c);
    }
    canvas.drawPath(
      Path()
        ..moveTo(-14, 21)
        ..lineTo(-7, 21)
        ..lineTo(-3, 16)
        ..lineTo(1, 26)
        ..lineTo(5, 21)
        ..lineTo(14, 21),
      Paint()
        ..color = white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_BandPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.progress != progress;
}
