import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

import 'key_store.dart';

/// 生物识别 / 设备凭据验证抽象接口。
abstract interface class BiometricAuth {
  Future<bool> isSupported();
  Future<bool> authenticate({required String reason});
}

/// 基于 `local_auth` 的真机验证实现。
class LocalBiometricAuth implements BiometricAuth {
  LocalBiometricAuth([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate({required String reason}) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        sensitiveTransaction: true,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    }
  }
}

/// 应用锁状态控制器（管理开关持久化、后台自动锁定与解锁流程）。
class AppLockController extends ChangeNotifier {
  AppLockController({
    required this._keyStore,
    required this._auth,
    this.lockGracePeriod = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final KeyStore _keyStore;
  final BiometricAuth _auth;
  final Duration lockGracePeriod;
  final DateTime Function() _clock;

  bool _enabled = false;
  bool _locked = false;
  bool _initialized = false;
  bool _authenticating = false;
  DateTime? _backgroundedAt;

  bool get enabled => _enabled;
  bool get locked => _locked;
  bool get initialized => _initialized;
  bool get authenticating => _authenticating;

  bool _disposed = false;
  bool failed = false;
  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void initializationFailed() {
    if (_disposed) return;
    failed = true;
    notifyListeners();
  }

  Future<void> init() async {
    final stored = await _keyStore
        .read(SecurityKeys.appLockEnabled)
        .timeout(const Duration(seconds: 10));
    if (_disposed) return;
    failed = false;
    _enabled = stored == 'true';
    _locked = _enabled;
    _initialized = true;
    notifyListeners();
  }

  Future<bool> isDeviceSupported() => _auth.isSupported();

  Future<bool> setEnabled(bool value) async {
    if (value) {
      final supported = await _auth.isSupported();
      if (!supported) return false;
      final ok = await _auth.authenticate(reason: '验证身份以启用 PulseLog 应用锁');
      if (!ok) return false;
    }
    await _keyStore.write(SecurityKeys.appLockEnabled, value.toString());
    if (_disposed) return false;
    _enabled = value;
    if (!value) _locked = false;
    notifyListeners();
    return true;
  }

  void onAppBackgrounded() {
    if (!_enabled) return;
    _backgroundedAt ??= _clock();
  }

  void onAppResumed() {
    if (!_enabled) return;
    final leftAt = _backgroundedAt;
    _backgroundedAt = null;
    if (leftAt == null) return;
    if (_clock().difference(leftAt) >= lockGracePeriod) {
      _locked = true;
      notifyListeners();
    }
  }

  Future<bool> unlock() async {
    if (!_locked || _authenticating) return !_locked;
    _authenticating = true;
    notifyListeners();
    try {
      final ok = await _auth.authenticate(reason: '解锁 PulseLog 查看个人健康档案');
      if (_disposed) return false;
      if (ok) _locked = false;
      return ok;
    } finally {
      _authenticating = false;
      if (!_disposed) notifyListeners();
    }
  }
}
