import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/pulse_ui.dart';

/// A previous reading anchors the ticks. It never populates the form until
/// the user chooses it or adjusts the ruler.
class WeightInput extends StatefulWidget {
  const WeightInput({super.key, required this.controller, required this.validator, this.previous});
  final TextEditingController controller;
  final FormFieldValidator<String> validator;
  final double? previous;
  @override
  State<WeightInput> createState() => _WeightInputState();
}

class _WeightInputState extends State<WeightInput> {
  static const _pitch = 12.0;
  double? _drag;
  final _focus = FocusNode();
  final _field = GlobalKey<FormFieldState<String>>();
  void _recheck() {
    if (_field.currentState?.hasError == true) _field.currentState?.validate();
  }

  @override
  void dispose() {
    _focus.dispose();

    super.dispose();
  }

  void _write(int tenths) {
    if (tenths <= 0) return;
    final s = (tenths / 10).toStringAsFixed(1);
    if (widget.controller.text == s) return;
    widget.controller.value = TextEditingValue(
      text: s,
      selection: TextSelection.collapsed(offset: s.length),
    );
    _recheck();
    HapticFeedback.selectionClick();
  }

  void _step(int? start, int delta) {
    if (start == null) {
      _focus.requestFocus();
      return;
    }
    _write(start + delta);
  }

  void _finish() {
    if (_drag != null) setState(() => _drag = null);
  }

  @override
  Widget build(BuildContext context) {
    final ink = PulseColors.inkOf(context), muted = PulseColors.mutedOf(context);
    final accent = PulseColors.isDark(context)
        ? PulseColors.vitalsLight
        : PulseColors.vitalsHeroStart;
    return FormField<String>(
      key: _field,
      validator: (_) => widget.validator(widget.controller.text),
      builder: (state) => BentoCard(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: widget.controller,
          builder: (context, editing, field) {
            final parsed = double.tryParse(editing.text.trim());
            final previous = widget.previous;
            final reference = editing.text.isEmpty ? previous : parsed;
            final ticks =
                reference != null && reference.isFinite && reference > 0 && reference < 1e8
                ? (reference * 10).round()
                : null;
            final base = _drag ?? ticks?.toDouble();
            return Column(
              children: [
                Row(
                  children: [
                    IconButton.filledTonal(
                      tooltip: '减少 0.1 千克',
                      style: IconButton.styleFrom(
                        foregroundColor: accent,
                        backgroundColor: accent.withValues(alpha: .09),
                      ),
                      onPressed: ticks != null && ticks > 1 ? () => _step(ticks, -1) : null,
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    Expanded(child: field!),
                    IconButton.filledTonal(
                      tooltip: '增加 0.1 千克',
                      style: IconButton.styleFrom(
                        foregroundColor: accent,
                        backgroundColor: accent.withValues(alpha: .09),
                      ),
                      onPressed: ticks == null ? null : () => _step(ticks, 1),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Semantics(
                  label: '体重刻度尺',
                  value: parsed == null ? '未填写' : '$parsed 千克',
                  increasedValue: ticks == null
                      ? null
                      : '${((ticks + 1) / 10).toStringAsFixed(1)} 千克',
                  decreasedValue: ticks == null || ticks <= 1
                      ? null
                      : '${((ticks - 1) / 10).toStringAsFixed(1)} 千克',
                  onIncrease: ticks == null ? null : () => _step(ticks, 1),
                  onDecrease: ticks == null || ticks <= 1 ? null : () => _step(ticks, -1),
                  child: GestureDetector(
                    key: const ValueKey('weight-ruler'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _focus.requestFocus(),
                    onHorizontalDragStart: ticks == null
                        ? null
                        : (_) {
                            _focus.unfocus();
                            _drag = ticks.toDouble();
                          },
                    onHorizontalDragUpdate: ticks == null
                        ? null
                        : (d) {
                            final next = math.max(
                              1.0,
                              (_drag ?? ticks.toDouble()) - d.delta.dx / _pitch,
                            );
                            setState(() => _drag = next);
                            _write(next.round());
                          },
                    onHorizontalDragEnd: (_) => _finish(),
                    onHorizontalDragCancel: _finish,
                    child: RepaintBoundary(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: base ?? 0.0, end: base ?? 0.0),
                        duration: _drag == null && base != null
                            ? PulseMotion.durationOf(context, const Duration(milliseconds: 90))
                            : Duration.zero,
                        curve: Curves.easeOutCubic,
                        builder: (_, v, _) => CustomPaint(
                          size: const Size(double.infinity, 70),
                          painter: _Ruler(
                            tenths: base == null ? null : v,
                            pitch: _pitch,
                            ink: ink,
                            accent: accent,
                            muted: muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (previous != null && previous.isFinite && previous > 0)
                  TextButton.icon(
                    key: const ValueKey('weight-previous'),
                    style: TextButton.styleFrom(
                      foregroundColor: muted,
                      minimumSize: const Size(44, 40),
                    ),
                    icon: const Icon(Icons.history_rounded, size: 17),
                    onPressed: () => _write((previous * 10).round()),
                    label: Text('上次 ${previous.toStringAsFixed(1)} kg'),
                  )
                else
                  IconButton(
                    tooltip: '输入体重',
                    icon: Icon(Icons.keyboard_alt_outlined, color: muted),
                    onPressed: () => _focus.requestFocus(),
                  ),
                if (state.errorText != null)
                  Text(
                    state.errorText!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
              ],
            );
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 56),
                  child: IntrinsicWidth(
                    child: TextField(
                      key: const ValueKey('weight-number'),
                      focusNode: _focus,
                      controller: widget.controller,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.w800,
                        color: ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                      decoration: InputDecoration.collapsed(
                        hintText: '—',
                        hintStyle: TextStyle(color: muted),
                      ),
                      onChanged: (_) => _recheck(),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                'kg',
                style: TextStyle(color: muted, fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Ruler extends CustomPainter {
  const _Ruler({
    required this.tenths,
    required this.pitch,
    required this.ink,
    required this.muted,
    required this.accent,
  });
  final double? tenths;
  final double pitch;
  final Color ink, muted, accent;
  @override
  void paint(Canvas c, Size size) {
    final cx = size.width / 2;
    final center = tenths ?? 0;
    final extent = (cx / pitch).ceil();
    final tick = Paint()..strokeCap = StrokeCap.round;
    final labels = TextPainter(textDirection: TextDirection.ltr);
    c.save();
    c.clipRect(Offset.zero & size);
    for (var i = center.floor() - extent; i <= center.ceil() + extent; i++) {
      if (tenths != null && i < 0) continue;
      final x = cx + (i - center) * pitch;
      if (x < 0 || x > size.width) continue;
      final major = i % 10 == 0;
      final alpha = (1 - math.pow((x - cx).abs() / cx, 3)).clamp(.0, 1.0).toDouble();
      final h = major
          ? 29.0
          : i % 5 == 0
          ? 22.0
          : 14.0;
      c.drawLine(
        Offset(x, 39 - h),
        Offset(x, 39),
        tick
          ..strokeWidth = major ? 2.4 : 1.6
          ..color = (major ? ink : muted).withValues(alpha: alpha * (major ? .85 : .48)),
      );
      if (major && tenths != null) {
        labels.text = TextSpan(
          text: '${i ~/ 10}',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontFamily: 'Roboto',
            fontSize: 13,
            color: ink.withValues(alpha: alpha),
          ),
        );
        labels.layout();
        labels.paint(c, Offset(x - labels.width / 2, 45));
      }
    }
    labels.dispose();
    c.drawLine(
      Offset(cx, 5),
      Offset(cx, 40),
      tick
        ..strokeWidth = 3.6
        ..color = accent,
    );
    c.drawCircle(Offset(cx, 5), 4, tick);
    c.restore();
  }

  @override
  bool shouldRepaint(_Ruler old) =>
      old.tenths != tenths || old.ink != ink || old.accent != accent || old.muted != muted;
}
