import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';

/// Prompts are inserted into the composer, never sent on the user's behalf.
class AgentTopics extends StatefulWidget {
  const AgentTopics({super.key, required this.onPick});
  final ValueChanged<String> onPick;

  @override
  State<AgentTopics> createState() => _AgentTopicsState();
}

class _AgentTopicsState extends State<AgentTopics> {
  static const topics = [
    (
      '营养搭配',
      Icons.ramen_dining_rounded,
      PulseColors.dietHeroStart,
      ['食堂午餐怎么搭配，既省钱又能吃饱？', '我想增肌，早餐不喝牛奶可以怎么搭？', '帮我回顾近 7 天的饮食，哪些信息值得补记？'],
    ),
    (
      '健康管理',
      Icons.favorite_rounded,
      PulseColors.vitals,
      ['帮我回顾最近 7 天的生活记录', '这周睡眠怎么样？给我一个能坚持的调整建议', '我刚喝了 350 ml 温水'],
    ),
    (
      '运动训练',
      Icons.directions_run_rounded,
      PulseColors.workoutHeroStart,
      ['每周能练三次，帮我安排一个新手训练计划', '5 公里跑了 32 分钟，平均配速是多少？', '今天跑步 5 公里，用时 32 分钟'],
    ),
    (
      '康复指导',
      Icons.self_improvement_rounded,
      PulseColors.sleep,
      ['久坐后肩颈发紧，哪些情况要先去检查？', '跑完步膝盖不舒服，恢复前要确认什么？', '休息两周后，怎样逐步恢复训练？'],
    ),
  ];
  int selected = 1;

  @override
  Widget build(BuildContext context) {
    final dark = PulseColors.isDark(context);
    final current = topics[selected];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (final (i, item) in topics.indexed)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i == 3 ? 0 : 6),
                  child: Semantics(
                    button: true,
                    selected: i == selected,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => setState(() => selected = i),
                      child: AnimatedContainer(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: i == selected
                              ? item.$3.withValues(alpha: dark ? 0.24 : 0.12)
                              : PulseColors.surfaceOf(context),
                          border: Border.all(
                            color: i == selected
                                ? item.$3.withValues(alpha: .36)
                                : Colors.transparent,
                          ),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              item.$2,
                              color: dark ? Color.lerp(item.$3, Colors.white, .32) : item.$3,
                              size: 24,
                            ),
                            const SizedBox(height: 7),
                            Text(
                              item.$1,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontWeight: i == selected ? FontWeight.w800 : FontWeight.w600,
                                fontSize: 12.5,
                                color: PulseColors.inkOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 165),
          child: GroupedListCard(
            key: ValueKey(selected),
            dividerIndent: 16,
            children: [
              for (final example in current.$4)
                InkWell(
                  onTap: () => widget.onPick(example),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            example,
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.35,
                              color: PulseColors.inkOf(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(
                          Icons.north_west_rounded,
                          size: 16,
                          color: PulseColors.mutedOf(context),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class AgentAnswer extends StatelessWidget {
  const AgentAnswer(this.content, {super.key});
  final String content;

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n');
    final spans = <InlineSpan>[];
    var code = false;
    for (final (i, line) in lines.indexed) {
      if (i > 0) spans.add(const TextSpan(text: '\n'));
      if (line.startsWith('```')) code = !code;
      if (code || line.startsWith('```')) {
        spans.add(
          TextSpan(
            text: line,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
        );
        continue;
      }
      final heading = RegExp(r'^#{1,4}\s+').firstMatch(line);
      final body = line.substring(heading?.end ?? 0).replaceFirst(RegExp(r'^[-*] '), '•  ');
      final parts = body.split('**');
      if (parts.length.isEven) {
        spans.add(TextSpan(text: body));
      } else {
        for (final (j, part) in parts.indexed) {
          spans.add(
            TextSpan(
              text: part,
              style: TextStyle(
                fontSize: heading == null ? null : 16,
                fontWeight: j.isOdd || heading != null ? FontWeight.w800 : FontWeight.w400,
              ),
            ),
          );
        }
      }
    }
    return SelectableText.rich(
      TextSpan(
        children: spans,
        style: TextStyle(fontSize: 15, height: 1.55, color: PulseColors.inkOf(context)),
      ),
    );
  }
}
