import 'dart:convert';
import 'dart:math';

import '../../../core/security/key_store.dart';

/// 小米运动健康会话凭证（**绝不含密码**，仅存系统密钥库 Android Keystore / iOS Keychain）。
class XiaomiSession {
  const XiaomiSession({
    required this.ssecurity,
    required this.serviceToken,
    required this.cUserId,
    required this.userId,
    required this.deviceId,
    this.passToken = '',
    this.sessionAtMs = 0,
    this.region = 'cn',
  });

  final String ssecurity;
  final String serviceToken;
  final String cUserId;
  final String userId;
  final String deviceId;
  final String passToken;
  final int sessionAtMs;
  final String region;

  bool get isValid =>
      ssecurity.isNotEmpty && serviceToken.isNotEmpty && cUserId.isNotEmpty;

  bool get canRefresh => passToken.isNotEmpty && cUserId.isNotEmpty;

  XiaomiSession copyWith({
    String? ssecurity,
    String? serviceToken,
    String? cUserId,
    String? userId,
    String? passToken,
    int? sessionAtMs,
  }) =>
      XiaomiSession(
        ssecurity: ssecurity ?? this.ssecurity,
        serviceToken: serviceToken ?? this.serviceToken,
        cUserId: cUserId ?? this.cUserId,
        userId: userId ?? this.userId,
        deviceId: deviceId,
        passToken: passToken ?? this.passToken,
        sessionAtMs: sessionAtMs ?? this.sessionAtMs,
        region: region,
      );

  Map<String, Object?> toJson() => {
        'ssecurity': ssecurity,
        'service_token': serviceToken,
        'cuser_id': cUserId,
        'user_id': userId,
        'device_id': deviceId,
        'pass_token': passToken,
        'session_at_ms': sessionAtMs,
        'region': region,
      };

  static XiaomiSession? fromJson(Map<String, dynamic> map) {
    final sec = map['ssecurity']?.toString() ?? '';
    final tok = map['service_token']?.toString() ?? '';
    final cuid = map['cuser_id']?.toString() ?? '';
    if (sec.isEmpty || tok.isEmpty || cuid.isEmpty) return null;
    return XiaomiSession(
      ssecurity: sec,
      serviceToken: tok,
      cUserId: cuid,
      userId: map['user_id']?.toString() ?? '',
      deviceId: map['device_id']?.toString() ?? XiaomiSessionStore.genDeviceId(),
      passToken: map['pass_token']?.toString() ?? '',
      sessionAtMs: (map['session_at_ms'] as num?)?.toInt() ?? 0,
      region: map['region']?.toString() ?? 'cn',
    );
  }
}

class XiaomiSessionStore {
  XiaomiSessionStore(this._keyStore);

  static const _storageKey = 'pulselog_xiaomi_mi_fitness_session_v1';
  static const _lastAutoSyncKey = 'pulselog_xiaomi_last_auto_sync_ms_v1';

  final KeyStore _keyStore;

  static String genDeviceId() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rng = Random.secure();
    return List.generate(16, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  Future<XiaomiSession?> load() async {
    final raw = await _keyStore.read(_storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return XiaomiSession.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(XiaomiSession session) async {
    await _keyStore.write(_storageKey, jsonEncode(session.toJson()));
  }

  Future<void> clear() async {
    await _keyStore.delete(_storageKey);
    await _keyStore.delete(_lastAutoSyncKey);
  }

  Future<int> getLastAutoSyncMs() async {
    final raw = await _keyStore.read(_lastAutoSyncKey);
    return int.tryParse(raw ?? '') ?? 0;
  }

  Future<void> setLastAutoSyncMs(int ms) =>
      _keyStore.write(_lastAutoSyncKey, ms.toString());
}
