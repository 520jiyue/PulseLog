import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android 窗口防截屏控制（iOS 由 Lifecycle PrivacyOverlay 覆盖后台快照）。
abstract final class ScreenSecurity {
  static const _channel = MethodChannel('com.pulselog/privacy');

  static Future<void> setSecureScreen(bool enabled) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setSecureScreen', {
        'enabled': enabled,
      });
    } catch (_) {
      // 忽略测试环境或不支持平台上的通道异常。
    }
  }
}
