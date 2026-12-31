import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';

/// 轻量 Muse 风渐变 AI 星球入口按钮（独立重绘层 + 微呼吸光晕）。
class AgentOrbButton extends StatefulWidget {
  const AgentOrbButton({
    super.key,
    required this.onTap,
    this.size = 38,
  });

  final VoidCallback onTap;
  final double size;

  @override
  State<AgentOrbButton> createState() => _AgentOrbButtonState();
}

class _AgentOrbButtonState extends State<AgentOrbButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = 0.0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: PulsePressable(
        onTap: widget.onTap,
        pressedScale: 0.9,
        enableHaptics: true,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, child) {
            final t = _pulse.value;
            return Container(
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    PulseColors.sleep,
                    PulseColors.water,
                    PulseColors.workout,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: PulseColors.sleep.withValues(alpha: 0.24 + t * 0.16),
                    blurRadius: 10 + t * 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: child,
            );
          },
          child: const Icon(
            Icons.auto_awesome_rounded,
            size: 19,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
