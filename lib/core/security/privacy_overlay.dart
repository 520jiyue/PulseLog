import 'package:material_ui/material_ui.dart';

import 'app_lock_service.dart';

/// 隐私遮罩与应用锁外壳。
///
/// 1. 应用切入后台/多任务切换器时立即遮盖内容，防止截屏泄露病历信息。
/// 2. 应用锁启用且处于锁定态时显示解锁页。
class PrivacyOverlay extends StatefulWidget {
  const PrivacyOverlay({super.key, required this.lockController, required this.child});

  final AppLockController lockController;
  final Widget child;

  @override
  State<PrivacyOverlay> createState() => _PrivacyOverlayState();
}

class _PrivacyOverlayState extends State<PrivacyOverlay> with WidgetsBindingObserver {
  bool _obscuredByLifecycle = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.lockController.addListener(_onLockChanged);
  }

  @override
  void didUpdateWidget(covariant PrivacyOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lockController != widget.lockController) {
      oldWidget.lockController.removeListener(_onLockChanged);
      widget.lockController.addListener(_onLockChanged);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.lockController.removeListener(_onLockChanged);
    super.dispose();
  }

  void _onLockChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        widget.lockController.onAppBackgrounded();
        if (!_obscuredByLifecycle) {
          setState(() => _obscuredByLifecycle = true);
        }
      case AppLifecycleState.resumed:
        widget.lockController.onAppResumed();
        if (_obscuredByLifecycle) {
          setState(() => _obscuredByLifecycle = false);
        }
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.lockController.initialized) {
      return Material(
        child: Center(
          child: widget.lockController.failed
              ? TextButton(
                  onPressed: () async {
                    try {
                      await widget.lockController.init();
                    } catch (_) {
                      widget.lockController.initializationFailed();
                    }
                  },
                  child: const Text('无法读取应用锁，点击重试'),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    final locked = widget.lockController.locked;
    final showMask = _obscuredByLifecycle || locked;

    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: showMask,
          child: ExcludeFocus(excluding: showMask, child: widget.child),
        ),
        if (showMask)
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 36,
                        backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                        child: Icon(
                          locked ? Icons.lock_outline : Icons.shield_outlined,
                          size: 36,
                          color: Theme.of(context).colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text('PulseLog 已保护', style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 8),
                      Text(
                        locked ? '请验证身份后查看个人健康档案' : '正在隐藏敏感健康信息',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      if (locked) ...[
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          onPressed: widget.lockController.authenticating
                              ? null
                              : () => widget.lockController.unlock(),
                          icon: const Icon(Icons.fingerprint),
                          label: Text(widget.lockController.authenticating ? '正在验证...' : '验证身份解锁'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
