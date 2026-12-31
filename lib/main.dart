import 'core/security/key_store.dart';
import 'core/security/screen_security.dart';

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'core/providers/app_providers.dart';
import 'core/security/privacy_overlay.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/pulse_ui.dart';
import 'features/agent/services/agent_controller.dart';
import 'features/agent/ui/agent_sheet.dart';
import 'features/agent/ui/ai_settings_screen.dart';
import 'features/daily_habits/daily_screen.dart';
import 'features/integrations/xiaomi/xiaomi_sync_controller.dart';
import 'features/settings_backup/profile_screen.dart';
import 'features/timeline/timeline_screen.dart';
import 'features/vitals/vitals_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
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

class _HomeShellState extends ConsumerState<HomeShell> with WidgetsBindingObserver {
  // 0 = 助手（AI-First 主页），1 = 今日，2 = 生活，3 = 体征，4 = 档案
  int _index = 0;
  int _lastSecondaryIndex = 1;
  final _daily = GlobalKey<DailyScreenState>();
  int _initialHabit = 0;

  final _composerCtrl = TextEditingController();
  final _picker = ImagePicker();
  Uint8List? _pendingImage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(xiaomiSyncControllerProvider.notifier).maybeAutoSync();
    });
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
    _composerCtrl.dispose();
    super.dispose();
  }

  void _selectIndex(int idx) {
    if (_index == idx) return;
    setState(() {
      _index = idx;
      if (idx > 0) _lastSecondaryIndex = idx;
    });
  }

  void _toggleHome() {
    FocusScope.of(context).unfocus();
    setState(() {
      _index = _index == 0 ? _lastSecondaryIndex : 0;
    });
  }

  Future<void> _pickImage(ImageSource source) async {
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

  Future<void> _sendFromDock() async {
    if (ref.read(agentControllerProvider).sending) return;
    final text = _composerCtrl.text.trim();
    final img = _pendingImage;
    if (text.isEmpty && img == null) return;

    final config = await ref.read(aiConfigFutureProvider.future);
    if (!mounted) return;
    if (!config.isConfigured) {
      FocusScope.of(context).unfocus();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            behavior: SnackBarBehavior.floating,
            content: const Text('请先配置 AI 模型密钥，你的内容和照片已保留'),
            action: SnackBarAction(
              label: '去配置',
              onPressed: () {
                Navigator.of(context)
                    .push(PulsePageRoute<void>(builder: (_) => const AiSettingsScreen()));
              },
            ),
          ),
        );
      return;
    }

    _composerCtrl.clear();
    setState(() => _pendingImage = null);
    FocusScope.of(context).unfocus();
    await ref.read(agentControllerProvider.notifier).sendMessage(text: text, imageBytes: img);
    if (mounted && ref.read(agentControllerProvider).error != null) {
      if (_composerCtrl.text.isEmpty) _composerCtrl.text = text;
      if (img != null) setState(() => _pendingImage ??= img);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (sending, conversation) = ref.watch(
      agentControllerProvider.select((s) => (s.sending, s.conversationId)),
    );
    final showAttachments =
        _pendingImage != null ||
        (conversation != null &&
            ref.watch(
              agentSessionMessagesProvider(conversation)
                  .select((value) => value.value?.isNotEmpty == true),
            ));
    final screens = [
      AgentSheet(
        embeddedInShell: true,
        composer: _composerCtrl,
        onOpenHabit: (tab) {
          _initialHabit = tab;
          _daily.currentState?.selectTab(tab);
          _selectIndex(2);
        },
        externalPendingImage: _pendingImage,
        onClearExternalImage: () => setState(() => _pendingImage = null),
        onPickCamera: () => _pickImage(ImageSource.camera),
        onPickGallery: () => _pickImage(ImageSource.gallery),
      ),
      const TimelineScreen(),
      DailyScreen(key: _daily, initialTab: _initialHabit),
      const VitalsScreen(),
      const ProfileScreen(),
    ];

    final dockComposer = Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 8, 0),
      child: Row(
        children: [
          if (showAttachments) ...[
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '拍照',
              icon: const Icon(Icons.camera_alt_outlined, size: 21),
              onPressed: sending ? null : () => _pickImage(ImageSource.camera),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: '相册',
              icon: const Icon(Icons.photo_outlined, size: 20),
              onPressed: sending ? null : () => _pickImage(ImageSource.gallery),
            ),
          ],
          Expanded(
            child: TextField(
              controller: _composerCtrl,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendFromDock(),
              decoration: const InputDecoration(
                hintText: '想记录什么？',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              ),
            ),
          ),
          const SizedBox(width: 4),
          PulsePressable(
            onTap: sending ? null : _sendFromDock,
            pressedScale: 0.9,
            child: Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [PulseColors.sleep, PulseColors.water]),
              ),
              child: const Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 19),
            ),
          ),
        ],
      ),
    );

    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: AnimatedTabStack(index: _index, children: screens),
      bottomNavigationBar: SplitMorphBottomDock(
        isHomeMode: _index == 0,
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
  }
}
