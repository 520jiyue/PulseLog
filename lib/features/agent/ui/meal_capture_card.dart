import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/scene_art.dart';
import '../../../core/widgets/action_motion.dart';

class MealCaptureCard extends StatelessWidget {
  const MealCaptureCard({super.key, required this.camera, required this.gallery});

  final VoidCallback camera, gallery;

  @override
  Widget build(BuildContext context) {
    final dark = PulseColors.isDark(context);
    final title = dark ? const Color(0xFFFFE7D0) : const Color(0xFF49250F);
    final detail = dark ? const Color(0xFFEDC5A6) : const Color(0xFF805131);
    final primary = dark ? const Color(0xFFFFBA79) : const Color(0xFFA23C0D);
    final large = MediaQuery.textScalerOf(context).scale(16) > 20;
    return SceneArt(
      Scene.meal,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 6,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '拍照记餐',
                          style: TextStyle(
                            color: title,
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'AI 估算 · 确认后保存',
                          style: TextStyle(color: detail, fontSize: 14, height: 1.55),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  flex: large ? 4 : 5,
                  child: Center(
                    child: CaptureFocus(
                      child: SizedBox.square(
                        dimension: 136,
                        child: Image.asset(
                          'assets/meal_bowl.png',
                          height: 136,
                          fit: BoxFit.contain,
                          excludeFromSemantics: true,
                          cacheWidth: 480,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: FilledButton.icon(
                    onPressed: camera,
                    style: FilledButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: dark ? const Color(0xFF411D0A) : Colors.white,
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.camera_alt_rounded, size: 20),
                    label: const Text('拍照', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: gallery,
                    style: FilledButton.styleFrom(
                      backgroundColor: dark ? const Color(0xFF63412E) : const Color(0xFFFFF8ED),
                      foregroundColor: title,
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                    ),
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('相册'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
