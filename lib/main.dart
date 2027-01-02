import 'dart:async';

import 'core/diagnostics/diagnostic_log.dart';
import 'core/security/key_store.dart';
import 'core/security/screen_security.dart';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'core/providers/app_providers.dart';
import 'core/security/privacy_overlay.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/pulse_ui.dart';
import 'features/agent/services/agent_controller.dart';
import 'features/agent/services/agent_policy.dart';
import 'features/agent/services/ai_provider_client.dart';
import 'features/agent/services/photo_recognition.dart';
import 'features/agent/ui/record_photo.dart';
import 'features/agent/ui/agent_sheet.dart';
import 'features/agent/ui/ai_settings_screen.dart';
import 'features/daily_habits/daily_screen.dart';
import 'features/integrations/xiaomi/xiaomi_sync_controller.dart';
import 'features/settings_backup/profile_screen.dart';
import 'features/settings_backup/support_screen.dart';
import 'features/timeline/timeline_screen.dart';
import 'features/vitals/vitals_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  DiagnosticLog.instance.installErrorHandlers();
  try {
    final pref = await const SecureKeyStore().read('pulselog_secure_screen_v1');
    await ScreenSecurity.setSecureScreen(pref != 'false');
  } catch (_) {
    await ScreenSecurity.setSecureScreen(true);
  }
  runApp(const ProviderScope(child: PulseLog()));
}

class PulseLog extends ConsumerWidget {
  const PulseLog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lockController = ref.watch(appLockControllerProvider);
    return MaterialApp(
      title: 'PulseLog',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.build(Brightness.light),
      darkTheme: AppTheme.build(Brightness.dark),
      builder: (context, child) =>
          PrivacyOverlay(lockController: lockController, child: child ?? const SizedBox.shrink()),
      home: const _ArchiveHome(),
    );
  }
}

class _ArchiveHome extends ConsumerWidget {
  const _ArchiveHome();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final boot = ref.watch(appBootstrapProvider);
    if (boot.isLoading || ref.watch(maintenanceProvider)) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (boot.hasError || boot.value == null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('无法打开本机档案，请检查设备解锁状态和剩余空间'),
              TextButton(
                onPressed: () => ref.invalidate(appBootstrapProvider),
                child: const Text('重试'),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.of(context)
                        .push(PulsePageRoute<void>(builder: (_) => const SupportScreen())),
                child: const Text('更新与反馈'),
              ),
            ],
          ),
        ),
      );
    }
    return HomeShell(key: ObjectKey(boot.value));
  }
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

enum _ComposerTip { photo, setup }

class _HomeShellState extends ConsumerState<HomeShell> with WidgetsBindingObserver {
  // 0 = 助手（AI-First 主页），1 = 今日，2 = 生活，3 = 体征，4 = 档案
  int _index = 0;
  int _lastSecondaryIndex = 1;
  final _trail = <int>[0];
  final _daily = GlobalKey<DailyScreenState>();
  DailyScreen? _dailyPage;

  final _composerCtrl = TextEditingController();
  static const _photoHintKey = 'pulselog_composer_photo_hint_v1';
  final _tip = ValueNotifier<_ComposerTip?>(null);
  Timer? _hintTimer;
  VoidCallback? _stopWaitingForUnlock;
  bool _hintHandled = false;
  RecordImage? _pendingImage;
  bool _picking = false;
  bool _checking = false;
  late final _assistant = AgentSheet(
    composer: _composerCtrl,
    onOpenHabit: (tab) {
      _dailyPage ??= DailyScreen(key: _daily, initialTab: tab);
      _daily.currentState?.selectTab(tab);
      _selectIndex(2);
    },
    onPickCamera: () => _pickImage(ImageSource.camera),
    onPickGallery: () => _pickImage(ImageSource.gallery),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _composerCtrl.addListener(_hideHintOnInput);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(xiaomiSyncControllerProvider.notifier).maybeAutoSync(coldStart: true);
      unawaited(_introducePhotos());
    });
  }

  Future<void> _introducePhotos() async {
    if (_hintHandled || _index != 0) return;
    final store = ref.read(keyStoreProvider);
    try {
      final seen = await store.read(_photoHintKey);
      if (!mounted || _hintHandled) return;
      if (seen != null) {
        _hintHandled = true;
        return;
      }
      final lock = ref.read(appLockControllerProvider);
      if (lock.locked) {
        void onUnlock() {
          if (lock.locked) return;
          lock.removeListener(onUnlock);
          _stopWaitingForUnlock = null;
          if (mounted) unawaited(_introducePhotos());
        }

        lock.addListener(onUnlock);
        _stopWaitingForUnlock = () => lock.removeListener(onUnlock);
        return;
      }
      if (_index != 0 ||
          ModalRoute.isCurrentOf(context) == false ||
          _pendingImage != null ||
          _composerCtrl.text.isNotEmpty ||
          _picking) {
        return;
      }
      _showTip(_ComposerTip.photo);
    } catch (_) {
      // The explicit empty-send hint still works without local storage.
    }
  }

  Future<void> _rememberPhotoHint() async {
    if (_hintHandled) return;
    _hintHandled = true;
    try {
      await ref.read(keyStoreProvider).write(_photoHintKey, '1');
    } catch (_) {
      // An optional UI preference must never block sending.
    }
  }

  void _showTip(_ComposerTip tip) {
    if (tip == _ComposerTip.photo) unawaited(_rememberPhotoHint());
    _hintTimer?.cancel();
    _tip.value = tip;
    _hintTimer = Timer(const Duration(seconds: 4), _hideTip);
  }

  void _hideHintOnInput() {
    if (_tip.value == null) return;
    if (_tip.value == _ComposerTip.setup || _composerCtrl.text.isNotEmpty) _hideTip();
  }

  void _hideTip() {
    _hintTimer?.cancel();
    _tip.value = null;
  }

  void _configureAi() {
    _hideTip();
    Navigator.of(context).push(PulsePageRoute<void>(builder: (_) => const AiSettingsScreen()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(xiaomiSyncControllerProvider.notifier).maybeAutoSync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hintTimer?.cancel();
    _stopWaitingForUnlock?.call();
    _tip.dispose();
    _composerCtrl.dispose();
    super.dispose();
  }

  void _selectIndex(int idx) {
    if (_index == idx) return;
    _hideTip();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (idx == 0) {
        _trail.removeRange(1, _trail.length);
      } else {
        _trail.remove(idx);
        _trail.add(idx);
      }
      if (idx == 2) _dailyPage ??= DailyScreen(key: _daily);
      _index = idx;
      if (idx > 0) _lastSecondaryIndex = idx;
    });
  }

  void _toggleHome() => _selectIndex(_index == 0 ? _lastSecondaryIndex : 0);

  void _back(bool didPop, Object? result) {
    if (didPop) return;
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    if (_trail.length > 1) {
      _trail.removeLast();
      _selectIndex(_trail.last);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_picking || _checking || ref.read(agentControllerProvider).sending) return;
    _hideTip();
    _picking = true;
    try {
      final image = await ref.read(pickRecordImageProvider)(source);
      if (!mounted || image == null) return;
      setState(() => _pendingImage = image);
    } catch (e) {
      if (!mounted) return;
      final message = e is AiProviderException ? e.message : '无法读取图片，请重试';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      _picking = false;
    }
  }

  Future<void> _sendFromDock() async {
    if (_checking || _picking || ref.read(agentControllerProvider).sending) return;
    final text = _composerCtrl.text.trim();
    final img = _pendingImage;
    if (text.isEmpty && img == null) {
      if (_composerCtrl.text.isEmpty) _showTip(_ComposerTip.photo);
      return;
    }

    _checking = true;
    bool configured;
    try {
      configured = (await ref.read(aiConfigFutureProvider.future)).isConfigured;
    } finally {
      _checking = false;
    }
    if (!mounted || _index != 0 || img != _pendingImage || text != _composerCtrl.text.trim()) {
      return;
    }
    if (!configured && !AgentPlan.forInput(text).emergency) {
      _showTip(_ComposerTip.setup);
      return;
    }

    _hideTip();
    _composerCtrl.clear();
    setState(() => _pendingImage = null);
    await ref
        .read(agentControllerProvider.notifier)
        .sendMessage(text: text, imageBytes: img?.bytes, imageMime: img?.mime ?? 'image/jpeg');
    if (mounted && ref.read(agentControllerProvider).error != null) {
      if (_composerCtrl.text.isEmpty && _pendingImage == null) {
        _composerCtrl.text = text;
        if (img != null) setState(() => _pendingImage = img);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final sending = ref.watch(agentControllerProvider.select((s) => s.sending));
    final screens = [
      _assistant,
      const TimelineScreen(),
      _dailyPage ?? const SizedBox.shrink(),
      const VitalsScreen(),
      const ProfileScreen(),
    ];

    final dockComposer = Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 3, 0),
      child: Row(
        children: [
          AnimatedSize(
            duration: PulseMotion.durationOf(context, PulseMotion.fast),
            curve: PulseMotion.smooth,
            alignment: Alignment.centerLeft,
            child: _pendingImage == null
                ? const SizedBox(width: 4)
                : _ComposerMedia(
                    image: _pendingImage!,
                    onPick: sending ? null : () => _pickImage(ImageSource.gallery),
                    onRemove: () {
                      _hideTip();
                      setState(() => _pendingImage = null);
                    },
                  ),
          ),
          Expanded(
            child: TextField(
              controller: _composerCtrl,
              textInputAction: TextInputAction.send,
              onEditingComplete: () => _composerCtrl.clearComposing(),
              onSubmitted: (_) => _sendFromDock(),
              decoration: InputDecoration(
                hint: _ComposerHint(visible: _tip),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              ),
            ),
          ),
          const SizedBox(width: 4),
          _SendButton(
            onSend: sending ? null : _sendFromDock,
            onPick: sending ? null : _pickImage,
            onMenuOpened: () {
              _hideTip();
              unawaited(_rememberPhotoHint());
            },
          ),
        ],
      ),
    );

    final shell = Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedTabStack(index: _index, children: screens),
          if (_index == 0)
            SafeArea(
              top: false,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ValueListenableBuilder<_ComposerTip?>(
                  valueListenable: _tip,
                  builder: (context, tip, _) => IgnorePointer(
                    ignoring: tip != _ComposerTip.setup,
                    child: AnimatedSwitcher(
                      duration: PulseMotion.durationOf(context, PulseMotion.fast),
                      switchInCurve: PulseMotion.smooth,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, .16),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: tip == _ComposerTip.setup ? _SetupPrompt(onTap: _configureAi) : null,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SplitMorphBottomDock(
        isHomeMode: _index == 0,
        hideLeftOnKeyboard: false,
        selectedTabIndex: (_index - 1).clamp(0, 3),
        onSelectTab: (tabIdx) => _selectIndex(tabIdx + 1),
        onToggleHome: _toggleHome,
        destinations: const [
          (Icons.today_outlined, Icons.today_rounded, '今日'),
          (Icons.water_drop_outlined, Icons.water_drop_rounded, '生活'),
          (Icons.monitor_heart_outlined, Icons.monitor_heart_rounded, '体征'),
          (Icons.folder_outlined, Icons.folder_rounded, '档案'),
        ],
        composer: dockComposer,
      ),
    );
    return Builder(
      builder: (context) => PopScope<Object?>(
        canPop: _trail.length == 1 && MediaQuery.viewInsetsOf(context).bottom == 0,
        onPopInvokedWithResult: _back,
        child: shell,
      ),
    );
  }
}

class _SetupPrompt extends StatelessWidget {
  const _SetupPrompt({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = PulseColors.isDark(context) ? const Color(0xffb2d6ff) : PulseColors.waterDeep;
    return Semantics(
      liveRegion: true,
      button: true,
      child: PulsePressable(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 292),
          margin: const EdgeInsets.fromLTRB(18, 0, 18, 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: PulseColors.surfaceOf(context),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: accent.withValues(alpha: .13)),
            boxShadow: const [
              BoxShadow(color: Color(0x220A255C), blurRadius: 22, offset: Offset(0, 5)),
            ],
          ),
          child: Row(
            children: [
              const SolidIconBadge(
                icon: Icons.auto_awesome_rounded,
                startColor: PulseColors.sleep,
                endColor: PulseColors.water,
                radius: 13,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'AI 尚未配置',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: PulseColors.inkOf(context),
                      ),
                    ),
                    Text(
                      '草稿已保留',
                      style: TextStyle(fontSize: 12, color: PulseColors.mutedOf(context)),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: ShapeDecoration(
                  color: accent.withValues(alpha: .1),
                  shape: const StadiumBorder(),
                ),
                padding: const EdgeInsets.fromLTRB(13, 8, 8, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '去配置',
                      style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    Icon(Icons.chevron_right_rounded, color: accent, size: 17),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComposerHint extends StatelessWidget {
  const _ComposerHint({required this.visible});
  final ValueNotifier<_ComposerTip?> visible;

  @override
  Widget build(BuildContext context) {
    final dark = PulseColors.isDark(context);
    final color = dark ? const Color(0xffb2d6ff) : PulseColors.waterDeep;
    final prompt = Text(
      '问点什么…',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).inputDecorationTheme.hintStyle,
    );
    return ValueListenableBuilder<_ComposerTip?>(
      valueListenable: visible,
      builder: (context, tip, _) {
        if (tip != _ComposerTip.photo) return prompt;
        return LayoutBuilder(
          builder: (context, space) {
            final roomy = space.maxWidth >= MediaQuery.textScalerOf(context).scale(174);
            return Row(
              mainAxisAlignment: roomy ? MainAxisAlignment.spaceBetween : MainAxisAlignment.end,
              children: [
                if (roomy) Flexible(child: prompt),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: TweenAnimationBuilder<double>(
                      duration: PulseMotion.durationOf(context, PulseMotion.normal),
                      tween: Tween(begin: 0, end: 1),
                      curve: PulseMotion.smooth,
                      builder: (context, value, child) => Transform.translate(
                        offset: Offset(-8 * (1 - value), 0),
                        child: Opacity(opacity: value, child: child),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '长按发图',
                            style: TextStyle(
                              color: color,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.arrow_forward_rounded, size: 17, color: color),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({required this.onSend, required this.onPick, required this.onMenuOpened});
  final VoidCallback onMenuOpened;

  final VoidCallback? onSend;
  final ValueChanged<ImageSource>? onPick;

  Future<void> _chooseSource(BuildContext context) async {
    final button = context.findRenderObject() as RenderBox;
    final overlay = Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final origin = button.localToGlobal(Offset.zero, ancestor: overlay);
    final height = (origin.dy - 8 - MediaQuery.viewPaddingOf(context).top).clamp(0.0, 108.0);
    final anchor = Rect.fromLTWH(origin.dx, origin.dy - height - 8, button.size.width, 0);
    onMenuOpened();
    HapticFeedback.selectionClick();
    final choice = await showMenu<ImageSource>(
      context: context,
      requestFocus: false,
      semanticLabel: '选择图片来源',
      position: RelativeRect.fromRect(anchor, Offset.zero & overlay.size),
      constraints: BoxConstraints(minWidth: 132, maxWidth: 192, maxHeight: height),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      color: PulseColors.surfaceOf(context),
      surfaceTintColor: Colors.transparent,
      elevation: 5,
      shadowColor: Colors.black26,
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(duration: PulseMotion.fast),
      items: [
        for (final (source, icon, label) in const [
          (ImageSource.gallery, Icons.photo_library_outlined, '相册'),
          (ImageSource.camera, Icons.camera_alt_outlined, '拍照'),
        ])
          PopupMenuItem(
            value: source,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 21,
                  color: PulseColors.isDark(context)
                      ? const Color(0xffb2d6ff)
                      : PulseColors.waterDeep,
                ),
                const SizedBox(width: 12),
                Flexible(child: Text(label)),
              ],
            ),
          ),
      ],
    );
    if (context.mounted && choice != null) onPick?.call(choice);
  }

  @override
  Widget build(BuildContext context) {
    return TextFieldTapRegion(
      child: Semantics(
        button: true,
        hint: '长按选择相册或拍照',
        child: Tooltip(
          message: '发送',
          triggerMode: TooltipTriggerMode.manual,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: onPick == null ? null : () => _chooseSource(context),
            child: PulsePressable(
              onTap: onSend,
              pressedScale: 0.90,
              child: const SizedBox.square(
                dimension: 48,
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: [PulseColors.sleep, PulseColors.water]),
                    ),
                    child: SizedBox.square(
                      dimension: 38,
                      child: Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 19),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ComposerMedia extends StatelessWidget {
  const _ComposerMedia({required this.image, required this.onPick, required this.onRemove});
  final RecordImage image;
  final VoidCallback? onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: '更换图片',
          child: PulsePressable(
            onTap: onPick,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(15),
              child: Image.memory(
                image.bytes,
                width: 42,
                height: 42,
                cacheWidth: 144,
                fit: BoxFit.cover,
                semanticLabel: '待发送图片',
                errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '移除图片',
          visualDensity: VisualDensity.compact,
          color: PulseColors.mutedOf(context),
          icon: const Icon(Icons.cancel_rounded, size: 21),
          onPressed: onRemove,
        ),
      ],
    );
  }
}
