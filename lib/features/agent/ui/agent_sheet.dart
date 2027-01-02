import '../models/meal_time.dart';
import '../../../core/widgets/record_time.dart';
import '../../../core/widgets/action_motion.dart';

import 'dart:isolate';
import 'dart:typed_data';

import '../../../core/vault/attachment_vault.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import '../../daily_habits/daily_habits_repository.dart';
import '../../workouts_sleep/sleep_workout_models.dart';
import '../../workouts_sleep/workout_editor.dart';
import '../models/agent_models.dart';
import '../services/action_draft_parser.dart';
import '../services/agent_controller.dart';
import 'ai_settings_screen.dart';
import 'meal_capture_card.dart';
import 'agent_topics.dart';

/// 首页和对话共用底部输入栏，示例、餐食卡与输入栏操作同一份草稿。
class AgentSheet extends ConsumerStatefulWidget {
  const AgentSheet({
    super.key,
    required this.composer,
    required this.onOpenHabit,
    required this.onPickCamera,
    required this.onPickGallery,
  });

  final TextEditingController composer;
  final ValueChanged<int> onOpenHabit;
  final VoidCallback onPickCamera;
  final VoidCallback onPickGallery;

  @override
  ConsumerState<AgentSheet> createState() => _AgentSheetState();
}

class _AgentSheetState extends ConsumerState<AgentSheet> {
  TextEditingController get _textCtrl => widget.composer;
  String? _lastExample;
  void _useExample(String example) {
    final current = _textCtrl.text;
    final next = current.trim().isEmpty || current == _lastExample
        ? example
        : '${current.trimRight()} $example';
    _lastExample = next == example ? example : null;
    _textCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  final _scrollCtrl = ScrollController();
  final _lastAnswer = GlobalKey();
  String? _visibleTail;
  void _followTail(List<AgentMessage> messages) {
    final tail = messages.lastOrNull;
    if (tail == null) {
      _visibleTail = null;
      return;
    }
    if (tail.id == _visibleTail) return;
    _visibleTail = tail.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients || _visibleTail != tail.id) return;
      if (tail.role == 'user') {
        _scrollCtrl.jumpTo(0);
      } else if (_scrollCtrl.offset < 80) {
        final ctx = _lastAnswer.currentContext;
        if (ctx != null && (ctx.size?.height ?? 0) > _scrollCtrl.position.viewportDimension - 24) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 1,
            duration: PulseMotion.normal,
            curve: PulseMotion.smooth,
          );
        }
      }
    });
  }

  Future<void> _history() async {
    final controller = ref.read(agentControllerProvider.notifier);
    final rows = await controller.conversations();
    if (!mounted) return;
    final current = ref.read(agentControllerProvider).conversationId;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: SectionTitle(title: '最近对话'),
            ),
            for (final row in rows)
              ListTile(
                leading: Icon(
                  Icons.chat_bubble_outline_rounded,
                  color: PulseColors.mutedOf(context),
                ),
                title: Text(row.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                selected: current == row.id,
                trailing: current == row.id ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.pop(context, row.id),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null || current == choice) return;
    await ref.read(agentControllerProvider.notifier).resume(choice);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(agentControllerProvider.notifier).ensureConversation();
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _openSettings() {
    Navigator.of(context).push(PulsePageRoute<void>(builder: (_) => const AiSettingsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(agentControllerProvider);
    final config = ref.watch(aiConfigFutureProvider).value ?? const AiConfig();
    final id = session.conversationId;
    final limit = id == null ? 0 : ref.watch(messageWindowProvider(id));
    final rows = id == null
        ? const <AgentMessage>[]
        : ref.watch(agentSessionMessagesProvider(id)).value ?? const <AgentMessage>[];
    final hasEarlier = rows.length > limit;
    final messages = hasEarlier ? rows.sublist(rows.length - limit) : rows;

    _followTail(messages);
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final actions = <Widget>[
      if (config.isConfigured)
        IconButton(
          tooltip: '最近对话',
          icon: const Icon(Icons.history_rounded, size: 21),
          onPressed: session.sending ? null : _history,
        ),
      if (messages.isNotEmpty || session.error != null)
        IconButton(
          tooltip: '新建对话',
          icon: const Icon(Icons.add_comment_outlined, size: 20),
          onPressed: session.sending
              ? null
              : () => ref.read(agentControllerProvider.notifier).startNewConversation(),
        ),
      if (config.isConfigured)
        IconButton(
          tooltip: 'AI 设置',
          icon: const Icon(Icons.tune_rounded, size: 21),
          onPressed: _openSettings,
        ),
    ];
    // 主内容区（欢迎态 / 对话流）
    final content = Expanded(
      child: messages.isEmpty && !session.sending
          ? ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
              children: [
                AgentTopics(onPick: _useExample),
                const SizedBox(height: 16),
                MealCaptureCard(camera: widget.onPickCamera, gallery: widget.onPickGallery),
              ],
            )
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: PulseMotion.durationOf(context, PulseMotion.fast),
              builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
              child: Align(
                alignment: Alignment.topCenter,
                child: ListView.builder(
                  // Only measure the whole conversation while it comfortably fits.
                  shrinkWrap:
                      messages.length <= 8 &&
                      messages.fold<int>(0, (n, m) => n + m.content.length) < 480,
                  findChildIndexCallback: (key) {
                    if (key is! ValueKey<String>) return null;
                    final i = messages.indexWhere((m) => m.id == key.value);
                    return i < 0 ? null : messages.length - 1 - i + (session.sending ? 1 : 0);
                  },
                  key: ValueKey(session.conversationId),
                  controller: _scrollCtrl,
                  reverse: true,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  itemCount: messages.length + (session.sending ? 1 : 0) + (hasEarlier ? 1 : 0),
                  itemBuilder: (context, idx) {
                    if (idx == 0 && session.sending) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.auto_awesome_rounded,
                              color: PulseColors.sleep,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              session.progress ?? '正在思考',
                              style: TextStyle(fontSize: 13, color: muted),
                            ),
                            const SizedBox(width: 8),
                            const ActivityIcon(Activity.thinking, color: PulseColors.water),
                          ],
                        ),
                      );
                    }
                    if (hasEarlier && idx == messages.length + (session.sending ? 1 : 0)) {
                      return Center(
                        child: TextButton.icon(
                          onPressed: () =>
                              ref.read(messageWindowProvider(id!).notifier).loadEarlier(),
                          icon: const Icon(Icons.history_rounded, size: 18),
                          label: const Text('更早的消息'),
                        ),
                      );
                    }
                    final message = messages[messages.length - 1 - idx + (session.sending ? 1 : 0)];
                    return _MessageBubble(
                      key: idx == 0 && message.role == 'assistant'
                          ? _lastAnswer
                          : ValueKey(message.id),
                      message: message,
                    );
                  },
                ),
              ),
            ),
    );
    final overview = _AssistantOverview(onOpenHabit: widget.onOpenHabit);
    // HomeShell 的 Scaffold 已将底栏及键盘的实际高度计入底部安全区。
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, space) {
          return Column(
            children: [
              if (space.maxHeight >= 168)
                // 首页概览
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 10, 10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Text(
                          '助手',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.0,
                            color: ink,
                          ),
                        ),

                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            config.isConfigured ? config.modelName : '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                        ),
                        ...actions,
                      ],
                    ),
                  ),
                ),
              if (space.maxHeight >= 300) overview,
              const SizedBox(height: 8),

              // 内联错误提示条（避免控制器错误被静默吞掉）
              if (session.error != null && session.error!.isNotEmpty)
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: space.maxHeight * .32),
                  child: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                      child: PulseNoticeBanner(
                        icon: Icons.error_outline_rounded,
                        tone: PulseNoticeTone.error,
                        message: session.error!,
                        actionLabel: !config.isConfigured ? '去配置' : null,
                        onAction: !config.isConfigured ? _openSettings : null,
                      ),
                    ),
                  ),
                ),

              content,
            ],
          );
        },
      ),
    );
  }
}

class _MessageBubble extends ConsumerWidget {
  const _MessageBubble({super.key, required this.message});

  final AgentMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUser = message.role == 'user';
    final drafts = ActionDraftParser.decodeDrafts(message.draftsJson);
    final muted = PulseColors.mutedOf(context);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (message.imageBlobId != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _EncryptedBlobThumb(blobId: message.imageBlobId!),
            ),
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * (isUser ? 0.80 : 0.92),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: isUser
                  ? (PulseColors.isDark(context) ? PulseColors.water : PulseColors.lightInk)
                  : PulseColors.surfaceOf(context),
              borderRadius: BorderRadius.circular(18),
              border: isUser
                  ? null
                  : Border.all(color: PulseColors.hairlineOf(context), width: 0.7),
            ),
            child: isUser
                ? SelectableText(
                    message.content,
                    style: const TextStyle(fontSize: 14.5, height: 1.45, color: Colors.white),
                  )
                : AgentAnswer(message.content),
          ),
          if (drafts.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final d in drafts)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _DraftActionCard(messageId: message.id, envelope: d),
              ),
          ],
          if (!isUser && message.modelName != null && message.modelName!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3, left: 6),
              child: Text(message.modelName!, style: TextStyle(fontSize: 10.5, color: muted)),
            ),
        ],
      ),
    );
  }
}

// A progress update or keyboard resize must not read and decrypt a photo again.
Future<Uint8List> _readMealPhoto(AttachmentVault vault, String path) =>
    Isolate.run(() => vault.readBytes(path));

final _mealPhotoProvider = FutureProvider.autoDispose.family<Uint8List?, String>((ref, id) async {
  final boot = ref.watch(appBootstrapProvider).value;
  if (boot == null) return null;
  final row = await (boot.database.select(
    boot.database.blobs,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null || !ref.mounted) return null;
  return _readMealPhoto(boot.vault, row.vaultRelPath);
});

class _EncryptedBlobThumb extends ConsumerWidget {
  const _EncryptedBlobThumb({required this.blobId});

  final String blobId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_mealPhotoProvider(blobId)).value;
    if (data == null) {
      return Container(
        width: 150,
        height: 112,
        decoration: BoxDecoration(
          color: PulseColors.sunkenOf(context),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.photo_rounded, color: Colors.grey),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.memory(data, width: 150, height: 112, cacheWidth: 420, fit: BoxFit.cover),
    );
  }
}

class _DraftActionCard extends ConsumerWidget {
  const _DraftActionCard({required this.messageId, required this.envelope});

  final String messageId;
  final AgentDraftEnvelope envelope;

  Future<void> _confirm(BuildContext context, WidgetRef ref, AgentDraftAction action) async {
    bool ok;
    try {
      ok = await ref
          .read(agentControllerProvider.notifier)
          .confirmDraft(messageId: messageId, draftId: envelope.id, action: action);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('记录保存失败，请检查内容后重试')));
      }
      return;
    }
    if (ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: Duration(milliseconds: 1400),
          content: SavedMark(label: '已保存'),
        ),
      );
    }
  }

  Future<void> _editMeal(BuildContext context, WidgetRef ref, MealDraftAction meal) async {
    var selected = meal.time;
    var mealType = MealType.fromCode(meal.mealType);
    final sumCtrl = TextEditingController(text: meal.summary);
    final calCtrl = TextEditingController(text: meal.caloriesKcal?.round().toString() ?? '');
    final pCtrl = TextEditingController(text: meal.proteinG?.round().toString() ?? '');
    final cCtrl = TextEditingController(text: meal.carbsG?.round().toString() ?? '');
    final fCtrl = TextEditingController(text: meal.fatG?.round().toString() ?? '');
    await showPulseSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('编辑饮食草稿', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(selected?.label ?? '选择用餐日期'),
                leading: const Icon(Icons.calendar_today_outlined),
                onTap: () async {
                  final t = selected?.local ?? DateTime.now();
                  final date = await showDatePicker(
                    context: ctx,
                    initialDate: DateTime(t.year, t.month, t.day),
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2100),
                    cancelText: '取消',
                    confirmText: '确定',
                    helpText: '用餐日期',
                  );
                  if (date != null && ctx.mounted) {
                    refresh(
                      () => selected = MealTime.fromLocal(
                        DateTime(date.year, date.month, date.day, t.hour, t.minute),
                        selected?.precision ?? 'date',
                      ),
                    );
                  }
                },
              ),
              Row(
                children: [
                  TextButton(
                    onPressed: selected == null
                        ? null
                        : () async {
                            final t = selected!.local;
                            final time = await pickRecordTime(
                              ctx,
                              t,
                              '用餐时间',
                              always: true,
                              initial: selected!.precision == 'date' ? null : t,
                            );
                            if (time != null && ctx.mounted) {
                              refresh(() => selected = MealTime.fromLocal(time, 'exact'));
                            }
                          },
                    child: const Text('调整时间'),
                  ),
                  TextButton(
                    onPressed: selected == null
                        ? null
                        : () {
                            final t = selected!.local;
                            refresh(
                              () => selected = MealTime.fromLocal(
                                DateTime(t.year, t.month, t.day),
                                'date',
                              ),
                            );
                          },
                    child: const Text('只记日期'),
                  ),
                  const Spacer(),
                  DropdownButton<MealType>(
                    value: mealType,
                    items: [
                      for (final t in MealType.values)
                        DropdownMenuItem(value: t, child: Text(t.label)),
                    ],
                    onChanged: (t) {
                      if (t != null) refresh(() => mealType = t);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: sumCtrl,
                decoration: const InputDecoration(labelText: '内容摘要'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: calCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '热量 (kcal)'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: pCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '蛋白(g)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: cCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '碳水(g)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: fCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '脂肪(g)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: selected == null
                    ? null
                    : () {
                        Navigator.of(ctx).pop();
                        final updated = meal.copyWith(
                          time: selected,
                          mealType: mealType.code,
                          summary: sumCtrl.text.trim().isEmpty ? meal.summary : sumCtrl.text.trim(),
                          caloriesKcal: double.tryParse(calCtrl.text.trim()),
                          proteinG: double.tryParse(pCtrl.text.trim()),
                          carbsG: double.tryParse(cCtrl.text.trim()),
                          fatG: double.tryParse(fCtrl.text.trim()),
                        );
                        _confirm(context, ref, updated);
                      },
                child: const Text('保存并确认记录'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final action = envelope.action;
    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);

    final (
      IconData icon,
      Color start,
      Color end,
      String badge,
      String title,
      String subtitle,
    ) = switch (action) {
      MealDraftAction m => (
        Icons.restaurant_rounded,
        PulseColors.diet,
        PulseColors.dietWarm,
        '${MealType.fromCode(m.mealType).label} · AI 估算',
        m.summary,
        [
          m.time?.label ?? '待补日期',
          if (m.caloriesKcal != null) '${m.caloriesKcal!.round()} kcal',
          if (m.proteinG != null) '蛋白 ${m.proteinG!.round()}g',
          if (m.carbsG != null) '碳水 ${m.carbsG!.round()}g',
          if (m.fatG != null) '脂肪 ${m.fatG!.round()}g',
        ].join(' · '),
      ),
      WaterDraftAction w => (
        Icons.water_drop_rounded,
        PulseColors.water,
        PulseColors.waterLight,
        '饮水草稿',
        '${DrinkType.fromCode(w.drinkType).label} +${w.amountMl} ml',
        '确认后写入今日喝水打卡',
      ),
      WorkoutDraftAction w => (
        WorkoutActivityType.fromCode(w.activityType).icon,
        PulseColors.workout,
        PulseColors.workoutLight,
        '运动草稿',
        '${WorkoutActivityType.fromCode(w.activityType).label} · ${w.durationMinutes} 分钟',
        [
          if (w.distanceMeters != null) '${(w.distanceMeters! / 1000).toStringAsFixed(2)} km',
          if (w.caloriesKcal != null) '${w.caloriesKcal!.round()} kcal',
          if (w.avgHr != null || w.maxHr != null) '${workoutHeartLabel(w.avgHr, w.maxHr)} bpm',
          if (w.note.isNotEmpty) w.note,
        ].join(' · '),
      ),
      VitalDraftAction v => (
        Icons.monitor_heart_rounded,
        PulseColors.vitals,
        PulseColors.vitalsLight,
        '体征草稿',
        v.secondaryValue != null
            ? '血压 ${v.value.round()}/${v.secondaryValue!.round()} mmHg'
            : '${v.metricType} ${v.value} ${v.unit}',
        '确认后写入体征趋势',
      ),
    };

    return BentoCard(
      padding: const EdgeInsets.all(14),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SolidIconBadge(
                icon: icon,
                startColor: start,
                endColor: end,
                size: 32,
                iconSize: 16,
                radius: 10,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      badge,
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: start),
                    ),
                    Text(
                      title,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ink),
                    ),
                  ],
                ),
              ),
              if (envelope.status == DraftStatus.confirmed)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: PulseColors.workout.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Text(
                    '已记录',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: PulseColors.workout,
                    ),
                  ),
                )
              else if (envelope.status == DraftStatus.discarded)
                Text('已忽略', style: TextStyle(fontSize: 12, color: muted)),
            ],
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(subtitle, style: TextStyle(fontSize: 12.5, color: muted)),
          ],
          if (action is MealDraftAction && action.items.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final it in action.items.take(6))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: PulseColors.sunkenOf(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${it.name}${it.caloriesKcal != null ? ' ${it.caloriesKcal!.round()}kcal' : ''}',
                      style: TextStyle(fontSize: 11, color: ink),
                    ),
                  ),
              ],
            ),
          ],
          if (envelope.status == DraftStatus.pending) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                TextButton(
                  onPressed: () => ref
                      .read(agentControllerProvider.notifier)
                      .discardDraft(messageId: messageId, draftId: envelope.id),
                  child: const Text('忽略'),
                ),
                if (action is WorkoutDraftAction)
                  TextButton(
                    onPressed: () => showWorkoutEditor(
                      context,
                      draft: action,
                      confirm: (value) => ref
                          .read(agentControllerProvider.notifier)
                          .confirmDraft(messageId: messageId, draftId: envelope.id, action: value),
                    ),
                    child: const Text('编辑'),
                  ),
                if (action is MealDraftAction)
                  TextButton(
                    onPressed: () => _editMeal(context, ref, action),
                    child: const Text('编辑'),
                  ),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: start,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  ),
                  onPressed: action is MealDraftAction && action.time == null
                      ? null
                      : () => _confirm(context, ref, action),
                  child: const Text('确认记录'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AssistantOverview extends ConsumerWidget {
  const _AssistantOverview({required this.onOpenHabit});
  final ValueChanged<int>? onOpenHabit;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final waterLogs =
        ref.watch(waterWindowProvider((day: localDay(now), limit: null))).value ?? const [];
    final mealLogs =
        ref.watch(mealWindowProvider((day: localDay(now), limit: null))).value ?? const [];
    final sleepList = ref.watch(sleepWeekProvider(localDay(now))).value ?? const [];
    final workouts = ref.watch(workoutWeekProvider(localDay(now))).value ?? const [];
    final todayWater = sumWaterForDay(waterLogs, now);
    final todayMeals = summarizeMealsForDay(mealLogs, now);
    final avgSleep = averageMainSleepMinutes(sleepList, nowLocal: now);
    final weeklyWorkouts = summarizeWorkouts(workouts, nowLocal: now);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: BentoCard(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
        child: Row(
          children: [
            for (final metric in [
              (Icons.water_drop_rounded, PulseColors.water, '饮水', '$todayWater', 'ml'),
              (Icons.restaurant_rounded, PulseColors.diet, '饮食', '${todayMeals.meals.length}', '餐'),
              (
                Icons.bedtime_rounded,
                PulseColors.sleep,
                '睡眠',
                avgSleep == null ? '—' : (avgSleep / 60).toStringAsFixed(1),
                avgSleep == null ? '' : 'h',
              ),
              (
                Icons.directions_run_rounded,
                PulseColors.workout,
                '运动',
                '${weeklyWorkouts.totalMinutes}',
                '分',
              ),
            ].indexed) ...[
              if (metric.$1 > 0)
                SizedBox(
                  height: 36,
                  child: VerticalDivider(width: 1, color: PulseColors.hairlineOf(context)),
                ),
              Expanded(
                child: PulseMetricChip(
                  icon: metric.$2.$1,
                  color: metric.$2.$2,
                  label: metric.$2.$3,
                  value: metric.$2.$4,
                  unit: metric.$2.$5,
                  period: const ['今日', '今日', '7 天均值', '近 7 天'][metric.$1],
                  onTap: () => onOpenHabit?.call(metric.$1),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
