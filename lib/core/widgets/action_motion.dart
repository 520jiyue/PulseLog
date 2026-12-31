import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Only indeterminate work animates continuously, and only while the page is active.
enum Activity { thinking, syncing }

class ActivityIcon extends StatefulWidget {
  const ActivityIcon(this.kind, {super.key, required this.color});
  final Activity kind;
  final Color color;
  @override
  State<ActivityIcon> createState() => _ActivityIconState();
}

class _ActivityIconState extends State<ActivityIcon> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: widget.kind == Activity.syncing
          ? RotationTransition(
              turns: _controller,
              child: Icon(Icons.sync_rounded, size: 20, color: widget.color),
            )
          : Semantics(
              label: '正在思考',
              liveRegion: true,
              child: CustomPaint(
                size: const Size(40, 26),
                painter: _Thinking(_controller, widget.color),
              ),
            ),
    );
  }
}

class _Thinking extends CustomPainter {
  _Thinking(this.time, this.color) : super(repaint: time);
  final Animation<double> time;
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 5; i++) {
      final f = math.pow(.5 - .5 * math.cos((time.value - .105 * i) * 2 * math.pi), 3).toDouble();
      final x = 4 + i * 8.0;
      c.drawLine(
        Offset(x, 12 - 8 * f),
        Offset(x, 14 + 8 * f),
        p..color = color.withValues(alpha: .5 + .5 * f),
      );
    }
  }

  @override
  bool shouldRepaint(_Thinking old) => time != old.time || color != old.color;
}

class SavedMark extends StatelessWidget {
  const SavedMark({super.key, required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 400),
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Transform.scale(scale: v, child: child),
        child: const Icon(Icons.check_circle_rounded, size: 22, color: Color(0xff3dcc9e)),
      ),
      const SizedBox(width: 9),
      Expanded(child: Text(label)),
    ],
  );
}

/// Focus brackets draw once, then settle around the camera target.
class CaptureFocus extends StatelessWidget {
  const CaptureFocus({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0.0, end: 1.0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 1100),
    curve: Curves.easeOutCubic,
    builder: (_, v, bowl) => CustomPaint(foregroundPainter: _Focus(v), child: bowl),
    child: RepaintBoundary(child: child),
  );
}

class _Focus extends CustomPainter {
  const _Focus(this.t);
  final double t;
  @override
  void paint(Canvas c, Size size) {
    final r = math.min(size.width, size.height) * (.47 + .055 * (1 - t));
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..color = Colors.white.withValues(alpha: .91);
    c.save();
    c.translate(size.width / 2, size.height / 2);
    for (var i = 0; i < 4; i++) {
      c.drawPath(
        Path()
          ..moveTo(-r + 18, -r)
          ..lineTo(-r + 9, -r)
          ..quadraticBezierTo(-r, -r, -r, -r + 9)
          ..lineTo(-r, -r + 18),
        p,
      );
      c.rotate(math.pi / 2);
    }
    if (t < 1) {
      final dy = (2 * t - 1) * r;
      c.drawLine(
        Offset(-r * .85, dy),
        Offset(r * .85, dy),
        p
          ..strokeWidth = 2
          ..color = Colors.white.withValues(alpha: math.sin(math.pi * t) * .9),
      );
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_Focus old) => old.t != t;
}
