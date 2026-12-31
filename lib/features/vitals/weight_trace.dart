import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import 'vital_models.dart';

/// The horizontal drag recognizer leaves vertical scrolling to the list.
/// Keep the line cached while only the cursor and the readout change.
class WeightTrace extends StatelessWidget {
  const WeightTrace({super.key, required this.points, required this.selection})
    : assert(points.length > 0);
  final List<TrendPoint> points;
  final ValueNotifier<int?> selection;

  @override
  Widget build(BuildContext context) {
    final muted = PulseColors.mutedOf(context);
    final line = PulseColors.hairlineOf(context);
    final surface = PulseColors.surfaceOf(context);
    final accent = PulseColors.isDark(context) ? PulseColors.vitalsLight : PulseColors.vitals;
    final format = DateFormat('yyyy年M月d日 HH:mm');
    String spoken(int i) =>
        '${format.format(points[i].localDateTime)}，${points[i].value.toStringAsFixed(1)} 千克';
    return LayoutBuilder(
      builder: (context, box) {
        final series = _Series(points, box.biggest);
        void choose(int i) {
          if ((selection.value ?? points.length - 1) == i) return;
          selection.value = i == points.length - 1 ? null : i;
          HapticFeedback.selectionClick();
        }

        void inspect(Offset local) => choose(series.closest(local.dx));
        return ValueListenableBuilder<int?>(
          valueListenable: selection,
          builder: (context, index, plot) {
            final i = (index ?? points.length - 1).clamp(0, points.length - 1);

            return Semantics(
              label: '体重趋势',
              value: spoken(i),
              increasedValue: i + 1 < points.length ? spoken(i + 1) : null,
              decreasedValue: i > 0 ? spoken(i - 1) : null,
              onIncrease: i + 1 < points.length ? () => choose(i + 1) : null,
              onDecrease: i > 0 ? () => choose(i - 1) : null,
              child: GestureDetector(
                key: const ValueKey('weight-trace'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => inspect(d.localPosition),
                onHorizontalDragStart: (d) => inspect(d.localPosition),
                onHorizontalDragUpdate: (d) => inspect(d.localPosition),
                child: plot,
              ),
            );
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: CustomPaint(painter: _Plot(series, muted, line, accent, surface)),
              ),
              RepaintBoundary(
                child: CustomPaint(painter: _Cursor(series, selection, accent, surface)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Series {
  _Series(this.points, Size size) {
    left = 40;
    right = math.max(left + 1, size.width - 16);
    bottom = size.height - 30;
    final lo = points.map((p) => p.value).reduce(math.min);
    final hi = points.map((p) => p.value).reduce(math.max);
    final middle = ((lo + hi) * 5).round() / 10;
    final step = math.max(.1, (math.max(hi - middle, middle - lo) * 5 - 1e-9).ceil() / 10);
    low = math.max(0.0, middle - 2 * step);
    increment = step;
    final t0 = points.first.timestampMs;
    final span = points.last.timestampMs - t0;
    dots = List.generate(points.length, (i) {
      final f = span > 0
          ? (points[i].timestampMs - t0) / span
          : points.length == 1
          ? .5
          : i / (points.length - 1);
      return Offset(left + f * (right - left), y(points[i].value));
    });
  }
  final List<TrendPoint> points;
  static const top = 12.0;
  late final double left, right, bottom, low, increment;
  late final List<Offset> dots;
  double y(double value) => bottom - (bottom - top) * (value - low) / (4 * increment);
  int closest(double x) {
    var lo = 0, hi = dots.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (x > (dots[mid].dx + dots[mid + 1].dx) / 2) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

class _Cursor extends CustomPainter {
  _Cursor(this.series, this.selection, this.accent, this.surface) : super(repaint: selection);
  final _Series series;
  final ValueListenable<int?> selection;
  final Color accent, surface;
  @override
  void paint(Canvas canvas, Size size) {
    final i = selection.value;
    final dot = series.dots[(i ?? series.dots.length - 1).clamp(0, series.dots.length - 1)];
    final brush = Paint();
    if (i != null) {
      canvas.drawLine(
        Offset(dot.dx, _Series.top),
        Offset(dot.dx, series.bottom),
        brush
          ..strokeWidth = 1.2
          ..color = accent.withValues(alpha: .55),
      );
    }
    canvas.drawCircle(dot, 11, brush..color = accent.withValues(alpha: .16));
    canvas.drawCircle(dot, 6.3, brush..color = surface);
    canvas.drawCircle(dot, 4.5, brush..color = accent);
  }

  @override
  bool shouldRepaint(_Cursor old) =>
      old.series != series ||
      old.selection != selection ||
      old.accent != accent ||
      old.surface != surface;
}

class _Plot extends CustomPainter {
  _Plot(this.series, this.muted, this.line, this.accent, this.surface);
  final _Series series;
  final Color muted, line, accent, surface;
  @override
  void paint(Canvas c, Size s) {
    final brush = Paint();
    final text = TextPainter(textDirection: TextDirection.ltr);
    final style = TextStyle(
      fontFamily: "Roboto",
      fontSize: 11.5,
      color: muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    void label(String value, double x, double y, {bool center = false}) {
      text.text = TextSpan(text: value, style: style);
      text.layout();
      final left = (center ? x - text.width / 2 : x).clamp(
        0.0,
        math.max(0.0, s.width - text.width),
      );
      text.paint(c, Offset(left.toDouble(), y - text.height / 2));
    }

    for (var j = 0; j <= 4; j++) {
      final v = series.low + series.increment * j;
      final y = series.y(v);
      label(v.toStringAsFixed(1), 0, y);
      c.drawLine(
        Offset(series.left, y),
        Offset(series.right, y),
        brush
          ..color = line
          ..strokeWidth = .85,
      );
    }
    final dots = series.dots;
    final first = series.points.first.localDateTime, last = series.points.last.localDateTime;
    final format = DateFormat(
      DateUtils.isSameDay(first, last)
          ? 'HH:mm'
          : first.year == last.year
          ? 'M/d'
          : 'yy/M/d',
    );
    final gap = first.year == last.year ? 50.0 : 69.0;
    final slots = math.min(4, 1 + ((series.right - series.left) / gap).floor());
    var prevX = -gap;
    String? prevLabel;
    for (int j = 0; j < slots; j++) {
      final end = j == slots - 1;
      final index = end
          ? dots.length - 1
          : series.closest(series.left + j * (series.right - series.left) / (slots - 1));
      final x = dots[index].dx;
      final value = format.format(series.points[index].localDateTime);
      if (x - prevX < gap || (!end && series.right - x < gap) || value == prevLabel) continue;
      label(value, x, s.height - 10, center: true);
      prevX = x;
      prevLabel = value;
    }
    text.dispose();
    if (dots.length == 1) return;
    final path = Path()..addPolygon(dots, false);
    final area = Path.from(path)
      ..lineTo(dots.last.dx, series.bottom)
      ..lineTo(dots.first.dx, series.bottom)
      ..close();
    c.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [accent.withValues(alpha: .21), accent.withValues(alpha: .015)],
        ).createShader(Rect.fromLTRB(series.left, _Series.top, series.right, series.bottom)),
    );
    c.drawPath(
      path,
      brush
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.8
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = accent,
    );
    if (dots.length <= 15) {
      brush.style = PaintingStyle.fill;
      for (final dot in dots) {
        c.drawCircle(dot, 4, brush..color = accent);
        c.drawCircle(dot, 2.1, brush..color = surface);
      }
    }
  }

  @override
  bool shouldRepaint(_Plot old) =>
      old.series != series ||
      old.muted != muted ||
      old.line != line ||
      old.accent != accent ||
      old.surface != surface;
}
