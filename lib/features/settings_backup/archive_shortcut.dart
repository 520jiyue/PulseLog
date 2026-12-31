import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';

enum ArchiveAction { review, medicines }

class ArchiveShortcut extends StatelessWidget {
  const ArchiveShortcut({
    super.key,
    required this.action,
    required this.caption,
    required this.onTap,
  });
  final ArchiveAction action;
  final String caption;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final review = action == ArchiveAction.review;
    final compact = MediaQuery.sizeOf(context).width < MediaQuery.textScalerOf(context).scale(345);
    final dark = PulseColors.isDark(context);
    final colors = review
        ? (dark
              ? const [Color(0xff3b2535), Color(0xff522638)]
              : const [Color(0xfffff3f5), Color(0xffffd6e1)])
        : (dark
              ? const [Color(0xff382d26), Color(0xff51351f)]
              : const [Color(0xfffff7e8), Color(0xffffe1ad)]);
    final accent = review
        ? (dark ? const Color(0xffffb8cb) : const Color(0xff9c3452))
        : (dark ? const Color(0xffffc681) : const Color(0xff884714));
    return Semantics(
      button: true,
      child: BentoCard(
        padding: EdgeInsets.zero,
        onTap: onTap,
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        child: Stack(
          children: [
            Positioned(
              right: 0,
              bottom: 1,
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: TweenAnimationBuilder<double>(
                    duration: PulseMotion.durationOf(context, const Duration(milliseconds: 620)),
                    curve: Curves.easeOutBack,
                    tween: Tween(begin: 0.0, end: 1.0),
                    builder: (_, t, child) => Transform.translate(
                      offset: Offset(8 * (1 - t), 12 * (1 - t)),
                      child: Transform.rotate(angle: (1 - t) * .24, child: child),
                    ),
                    child: SizedBox.square(
                      dimension: compact ? 56 : 72,
                      child: FittedBox(
                        child: CustomPaint(size: const Size(72, 72), painter: _ArchiveArt(action)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(15, 14, 11, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            review ? '就诊摘要' : '用药记录',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: PulseColors.inkOf(context),
                            ),
                          ),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, size: 18, color: accent),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 54,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Padding(
                        padding: EdgeInsets.only(right: compact ? 30 : 51),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            caption,
                            style: TextStyle(
                              color: accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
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

/// 静态矢量图只绘制一次，入场时整体移动。
class _ArchiveArt extends CustomPainter {
  const _ArchiveArt(this.action);
  final ArchiveAction action;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    void box(double x, double y, double w, double h, double radius, Color start, [Color? end]) {
      final rect = Rect.fromLTWH(x, y, w, h);
      paint.color = start;
      paint.shader = end == null
          ? null
          : LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [start, end],
            ).createShader(rect);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)), paint);
    }

    void cross(double x, double y, double l, Color color) {
      box(x - l / 2, y - l / 6, l, l / 3, l / 8, color);
      box(x - l / 6, y - l / 2, l / 3, l, l / 8, color);
    }

    const paper = Color(0xfffffdfb);
    final review = action == ArchiveAction.review;
    cross(61, 7, 5, Colors.white.withValues(alpha: .7));
    canvas.save();
    canvas.translate(37, 39);
    canvas.rotate(review ? .16 : .13);
    if (review) {
      box(-19, -25, 42, 54, 7, const Color(0x21b7164c));
      box(-21, -27, 42, 54, 7, const Color(0xffff98ab), const Color(0xffdb3167));
      box(-17, -22, 34, 44, 4, paper, const Color(0xffffe9ed));
      box(-10, -29, 20, 9, 4, const Color(0xff687994), const Color(0xff26375c));
      box(-5, -27, 10, 2, 1, const Color(0xffc4d4ed));
      cross(0, -10, 11, const Color(0xffed426a));
      for (final y in [0.0, 6.0, 12.0]) {
        box(-11, y, y == 12 ? 12 : 22, 2.8, 1.4, const Color(0xffc1a3af));
      }
      canvas.restore();
      canvas.save();
      canvas.translate(53, 48);
      canvas.rotate(.64);
      box(-3, -18, 6, 31, 2, const Color(0xffffda76), const Color(0xffff8a2c));
      box(-3, -18, 6, 6, 2, const Color(0xfffb7894));
      box(-2, 12, 4, 5, 2, const Color(0xff3b405e));
    } else {
      box(-17, -17, 39, 45, 11, const Color(0x258e470d));
      box(-13, -22, 26, 10, 3, const Color(0xffe3942c));
      box(-19, -19, 38, 45, 10, const Color(0xffffd178), const Color(0xffe37915));
      box(-19, -11, 38, 27, 4, paper, const Color(0xfffff0d0));
      cross(0, 2, 15, const Color(0xfffd8837));
      box(-17, -30, 34, 12, 4, const Color(0xfffffeff), const Color(0xffc6ccdb));
      for (double x = -13; x <= 13; x += 4) {
        box(x, -28, 1.6, 7, 1, const Color(0x3344546b));
      }
      canvas.restore();
      canvas.save();
      canvas.translate(18, 55);
      canvas.rotate(-.58);
      box(-15, -5, 30, 14, 7, const Color(0x338a480c));
      box(-15, -7, 30, 14, 7, paper, const Color(0xffe8e8f3));
      canvas.clipRect(const Rect.fromLTWH(-16, -8, 16, 16));
      box(-15, -7, 30, 14, 7, const Color(0xffff8c77), const Color(0xffed305a));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ArchiveArt old) => old.action != action;
}
