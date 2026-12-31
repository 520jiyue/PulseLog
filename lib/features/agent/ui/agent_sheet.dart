import '../models/meal_time.dart';
import '../../../core/widgets/record_time.dart';
import '../../../core/widgets/action_motion.dart';

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';
import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/pulse_ui.dart';
import '../../daily_habits/daily_habits_repository.dart';
import '../../workouts_sleep/sleep_workout_models.dart';
import '../models/agent_models.dart';
import '../services/action_draft_parser.dart';
import '../services/agent_controller.dart';
import 'ai_settings_screen.dart';
import 'meal_capture_card.dart';

enum AgentLaunchAction { none, cameraMeal, galleryMeal }

/// 打开 Muse 式全屏圆角 AI 助手对话抽屉（供饮食拍照等快捷入口调用）。
Future<void> showAgentSheet(
  BuildContext context, {
  AgentLaunchAction initialAction = AgentLaunchAction.none,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: PulseColors.canvasOf(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) =>
        FractionallySizedBox(heightFactor: 0.92, child: AgentSheet(initialAction: initialAction)),
  );
}

/// AI 助手主页与弹层复用视图。
/// 当 [embeddedInShell] 为 true 时，底部输入栏由主框架 `SplitMorphBottomDock` 统一承载，
/// 彻底告别「输入栏 + Tab 栏」双胶囊堆叠！
class AgentSheet extends ConsumerStatefulWidget {
  const AgentSheet({
    super.key,
    this.initialAction = AgentLaunchAction.none,
    this.embeddedInShell = false,
    this.composer,
    this.onOpenHabit,
    this.externalPendingImage,
    this.onClearExternalImage,
    this.onPickCamera,
    this.onPickGallery,
  });

  final AgentLaunchAction initialAction;
  final bool embeddedInShell;
  final TextEditingController? composer;

  /// 直接打开喝水、饮食、睡眠或运动分栏。
  final ValueChanged<int>? onOpenHabit;
  final Uint8List? externalPendingImage;
  final VoidCallback? onClearExternalImage;
  final VoidCallback? onPickCamera;
  final VoidCallback? onPickGallery;

  @override
  ConsumerState<AgentSheet> createState() => _AgentSheetState();
}

class _AgentSheetState extends ConsumerState<AgentSheet> {
  late final _textCtrl = widget.composer ?? TextEditingController();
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
  final _picker = ImagePicker();

  Uint8List? _pendingImage;
  bool _handledInitial = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(agentControllerProvider.notifier).ensureConversation();
      if (!mounted || _handledInitial) return;
      _handledInitial = true;
      if (widget.initialAction == AgentLaunchAction.cameraMeal) {
        await _pickImage(ImageSource.camera);
      } else if (widget.initialAction == AgentLaunchAction.galleryMeal) {
        await _pickImage(ImageSource.gallery);
      }
    });
  }

  @override
  void dispose() {
    if (widget.composer == null) _textCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    if (widget.embeddedInShell) {
      if (source == ImageSource.camera) {
        widget.onPickCamera?.call();
      } else {
        widget.onPickGallery?.call();
      }
      return;
    }
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 80,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() => _pendingImage = bytes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('获取图片失败：$e')));
    }
  }

  Future<void> _send() async {
    if (ref.read(agentControllerProvider).sending) return;
    final text = _textCtrl.text.trim();
    final img = _pendingImage ?? widget.externalPendingImage;
    if (text.isEmpty && img == null) return;

    final config = await ref.read(aiConfigFutureProvider.future);
    if (!mounted) return;
    if (!config.isConfigured) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
            content: const Text('请先配置 AI 模型密钥，你的内容和照片已保留'),
            action: SnackBarAction(label: '去配置', onPressed: _openSettings),
          ),
        );
      return;
    }

    _textCtrl.clear();
    setState(() => _pendingImage = null);
    widget.onClearExternalImage?.call();

    await ref.read(agentControllerProvider.notifier).sendMessage(text: text, imageBytes: img);
    if (!mounted) return;
    if (ref.read(agentControllerProvider).error != null) {
      if (_textCtrl.text.isEmpty) _textCtrl.text = text;
      if (img != null) setState(() => _pendingImage ??= img);
    }
    if (_scrollCtrl.hasClients) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: PulseMotion.normal,
          curve: PulseMotion.smooth,
        );
      }
    }
  }

  void _clearPhoto() {
    setState(() => _pendingImage = null);
    widget.onClearExternalImage?.call();
  }

  void _openSettings() {
    Navigator.of(context).push(PulsePageRoute<void>(builder: (_) => const AiSettingsScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(agentControllerProvider);
    final config = ref.watch(aiConfigFutureProvider).value ?? const AiConfig();
    final messages = session.conversationId == null
        ? const <AgentMessage>[]
        : (ref.watch(agentSessionMessagesProvider(session.conversationId!)).value ??
              const <AgentMessage>[]);

    final ink = PulseColors.inkOf(context);
    final muted = PulseColors.mutedOf(context);
    final embedded = widget.embeddedInShell;
    final previewImage = _pendingImage ?? widget.externalPendingImage;
    final keyboardBottom = embedded ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
    final dockReserve = embedded ? 96.0 + keyboardBottom : 18.0;

    final actions = <Widget>[
      if (messages.isNotEmpty || session.error != null)
        IconButton(
          tooltip: '新建对话',
          icon: const Icon(Icons.add_comment_outlined, size: 20),
          onPressed: () => ref.read(agentControllerProvider.notifier).startNewConversation(),
        ),
      if (config.isConfigured)
        IconButton(
          tooltip: 'AI 设置',
          icon: const Icon(Icons.tune_rounded, size: 21),
          onPressed: _openSettings,
        )
      else
        TextButton.icon(
          onPressed: _openSettings,
          icon: const Icon(Icons.tune_rounded, size: 19),
          label: const Text('配置 AI'),
        ),
    ];
    final body = Column(
      children: [
        if (!embedded) ...[
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: PulseColors.hairlineOf(context),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 10, 10),
            child: Row(
              children: [
                const SolidIconBadge(
                  icon: Icons.auto_awesome_rounded,
                  startColor: PulseColors.sleep,
                  endColor: PulseColors.water,
                  size: 34,
                  iconSize: 18,
                  radius: 11,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI 助手',
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: ink),
                      ),
                      if (config.isConfigured)
                        Text(
                          config.modelName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: muted),
                        ),
                    ],
                  ),
                ),
                ...actions,
              ],
            ),
          ),
          Divider(height: 1, color: PulseColors.hairlineOf(context)),
        ] else ...[
          // 首页概览
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 10, 10),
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
          if (keyboardBottom == 0 && messages.isEmpty && previewImage == null)
            _AssistantOverview(onOpenHabit: widget.onOpenHabit),
          const SizedBox(height: 8),
        ],

        // 内联错误提示条（避免控制器错误被静默吞掉）
        if (session.error != null && session.error!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: PulseNoticeBanner(
              icon: Icons.error_outline_rounded,
              tone: PulseNoticeTone.error,
              message: session.error!,
              actionLabel: !config.isConfigured ? '去配置' : null,
              onAction: !config.isConfigured ? _openSettings : null,
            ),
          ),

        // 主内容区（欢迎态 / 对话流）
        Expanded(
          child: messages.isEmpty
              ? ListView(
                  padding: EdgeInsets.fromLTRB(18, 8, 18, dockReserve),
                  children: [
                    if (previewImage == null) ...[
                      MealCaptureCard(
                        camera: () => _pickImage(ImageSource.camera),
                        gallery: () => _pickImage(ImageSource.gallery),
                      ),
                      const SizedBox(height: 20),
                      const SectionTitle(title: '试着这样说'),
                      GroupedListCard(
                        dividerIndent: 52,
                        children: [
                          for (final (icon, color, example) in const [
                            (Icons.water_drop_rounded, PulseColors.water, '我刚喝了 350 ml 温水'),
                            (
                              Icons.directions_run_rounded,
                              PulseColors.workout,
                              '今天跑步 5 公里，用时 32 分钟',
                            ),
                            (Icons.insights_rounded, PulseColors.sleep, '帮我回顾最近 7 天的生活记录'),
                          ])
                            InkWell(
                              onTap: () => _useExample(example),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                                child: Row(
                                  children: [
                                    Icon(icon, color: color, size: 22),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        example,
                                        style: TextStyle(
                                          color: ink,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(Icons.south_east_rounded, size: 17, color: muted),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ] else
                      Column(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: Image.memory(
                              previewImage,
                              width: double.infinity,
                              height: 226,
                              fit: BoxFit.contain,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text('可以补充吃饭的日期或餐次', style: TextStyle(color: muted)),
                          TextButton.icon(
                            onPressed: _clearPhoto,
                            icon: const Icon(Icons.close_rounded, size: 18),
                            label: const Text('移除照片'),
                          ),
                        ],
                      ),
                  ],
                )
              : ListView.builder(
                  controller: _scrollCtrl,
                  padding: EdgeInsets.fromLTRB(16, 12, 16, dockReserve),
                  itemCount: messages.length + (session.sending ? 1 : 0),
                  itemBuilder: (context, idx) {
                    if (idx == messages.length) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          children: [
                            Icon(Icons.auto_awesome_rounded, color: PulseColors.sleep, size: 20),
                            SizedBox(width: 8),
                            ActivityIcon(Activity.thinking, color: PulseColors.water),
                          ],
                        ),
                      );
                    }
                    return _MessageBubble(message: messages[idx]);
                  },
                ),
        ),

        // 待发送图片预览（紧贴底部底座上方，兼容软键盘高度）
        if (previewImage != null && messages.isNotEmpty)
          Container(
            padding: EdgeInsets.fromLTRB(18, 6, 18, embedded ? (90 + keyboardBottom) : 4),
            alignment: Alignment.centerLeft,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.memory(previewImage, width: 68, height: 68, fit: BoxFit.cover),
                ),
                Positioned(
                  right: -6,
                  top: -6,
                  child: GestureDetector(
                    onTap: _clearPhoto,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: PulseColors.lightInk,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded, size: 13, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),

        // 仅弹层模式渲染自有底部输入栏；主页模式由 SplitMorphBottomDock 统一承载
        if (!embedded)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
            decoration: BoxDecoration(
              color: PulseColors.surfaceOf(context),
              border: Border(top: BorderSide(color: PulseColors.hairlineOf(context))),
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  if (messages.isNotEmpty || previewImage != null) ...[
                    IconButton(
                      tooltip: '拍照',
                      icon: const Icon(Icons.camera_alt_outlined),
                      onPressed: session.sending ? null : () => _pickImage(ImageSource.camera),
                    ),
                    IconButton(
                      tooltip: '相册',
                      icon: const Icon(Icons.photo_outlined),
                      onPressed: session.sending ? null : () => _pickImage(ImageSource.gallery),
                    ),
                  ],
                  Expanded(
                    child: TextField(
                      controller: _textCtrl,
                      minLines: 1,
                      maxLines: 3,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: '想记录什么？',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  PulsePressable(
                    onTap: session.sending ? null : _send,
                    pressedScale: 0.9,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(colors: [PulseColors.sleep, PulseColors.water]),
                      ),
                      child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    if (!embedded) {
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: body,
      );
    }
    return Scaffold(body: SafeArea(bottom: false, child: body));
  }
}

class _MessageBubble extends ConsumerWidget {
  const _MessageBubble({required this.message});

  final AgentMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isUser = message.role == 'user';
    final drafts = ActionDraftParser.decodeDrafts(message.draftsJson);
    final ink = PulseColors.inkOf(context);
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
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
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
            child: Text(
              message.content,
              style: TextStyle(fontSize: 14.5, height: 1.45, color: isUser ? Colors.white : ink),
            ),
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

class _EncryptedBlobThumb extends ConsumerWidget {
  const _EncryptedBlobThumb({required this.blobId});

  final String blobId;

  Future<Uint8List?> _loadBytes(WidgetRef ref) async {
    final boot = ref.read(appBootstrapProvider).value;
    if (boot == null) return null;
    final row = await (boot.database.select(
      boot.database.blobs,
    )..where((t) => t.id.equals(blobId))).getSingleOrNull();
    if (row == null) return null;
    return boot.vault.readBytes(row.vaultRelPath);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<Uint8List?>(
      future: _loadBytes(ref),
      builder: (context, snap) {
        final data = snap.data;
        if (data == null) {
          return Container(
            width: 120,
            height: 90,
            decoration: BoxDecoration(
              color: PulseColors.sunkenOf(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.photo_rounded, color: Colors.grey),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Image.memory(data, width: 150, height: 112, fit: BoxFit.cover),
        );
      },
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
        Icons.directions_run_rounded,
        PulseColors.workout,
        PulseColors.workoutLight,
        '运动草稿',
        '${WorkoutActivityType.fromCode(w.activityType).label} · ${w.durationMinutes} 分钟',
        [
          if (w.distanceMeters != null) '${(w.distanceMeters! / 1000).toStringAsFixed(2)} km',
          if (w.caloriesKcal != null) '${w.caloriesKcal!.round()} kcal',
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
