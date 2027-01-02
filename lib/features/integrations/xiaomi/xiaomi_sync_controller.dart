import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/diagnostics/diagnostic_log.dart';
import '../../../core/providers/app_providers.dart';
import '../wearable_sync_service.dart';
import 'xiaomi_auth_client.dart';
import 'xiaomi_mi_fitness_connector.dart';
import 'xiaomi_session_store.dart';

/// 小米运动健康直连同步状态。
class XiaomiSyncState {
  const XiaomiSyncState({
    this.loaded = false,
    this.session,
    this.syncing = false,
    this.lastSyncMs = 0,
    this.lastResult,
    this.lastError,
  });

  final bool loaded;
  final XiaomiSession? session;
  final bool syncing;
  final int lastSyncMs;
  final SyncResult? lastResult;
  final String? lastError;

  bool get connected => session != null && session!.isValid;

  XiaomiSyncState copyWith({
    bool? loaded,
    XiaomiSession? session,
    bool clearSession = false,
    bool? syncing,
    int? lastSyncMs,
    SyncResult? lastResult,
    String? lastError,
    bool clearError = false,
  }) => XiaomiSyncState(
    loaded: loaded ?? this.loaded,
    session: clearSession ? null : (session ?? this.session),
    syncing: syncing ?? this.syncing,
    lastSyncMs: lastSyncMs ?? this.lastSyncMs,
    lastResult: lastResult ?? this.lastResult,
    lastError: clearError ? null : (lastError ?? this.lastError),
  );
}

final xiaomiSessionStoreProvider = Provider<XiaomiSessionStore>((ref) {
  return XiaomiSessionStore(ref.watch(keyStoreProvider));
});

final xiaomiAuthClientProvider = Provider<XiaomiAuthClient>((ref) {
  return XiaomiAuthClient();
});

final xiaomiConnectorProvider = Provider<XiaomiMiFitnessConnector>((ref) {
  return XiaomiMiFitnessConnector(
    sessionStore: ref.watch(xiaomiSessionStoreProvider),
    authClient: ref.watch(xiaomiAuthClientProvider),
  );
});

final xiaomiSyncControllerProvider = NotifierProvider<XiaomiSyncController, XiaomiSyncState>(
  XiaomiSyncController.new,
);

/// 负责小米运动健康（国行直连）的会话管理、手动同步与静默自动增量同步。
/// 冷启动直接同步，回到前台时节流 15 分钟，失败静默吞掉，绝不弹出打扰用户的报错框。
class XiaomiSyncController extends Notifier<XiaomiSyncState> {
  static const int autoSyncMinIntervalMs = 15 * 60 * 1000;
  bool _loadingFutureStarted = false;

  @override
  XiaomiSyncState build() {
    if (!_loadingFutureStarted) {
      _loadingFutureStarted = true;
      Future.microtask(reloadSession);
    }
    return const XiaomiSyncState();
  }

  Future<void> reloadSession() async {
    final store = ref.read(xiaomiSessionStoreProvider);
    final session = await store.load();
    final lastMs = await store.getLastAutoSyncMs();
    if (!ref.mounted) return;
    state = state.copyWith(
      loaded: true,
      session: session,
      clearSession: session == null,
      lastSyncMs: lastMs,
    );
  }

  Future<SyncResult?> onSignedIn(XiaomiSession session) async {
    if (state.syncing || ref.read(maintenanceProvider)) throw StateError('请等待当前任务结束再切换账号');
    final store = ref.read(xiaomiSessionStoreProvider);
    await store.save(session);
    if (!ref.mounted) return null;
    await store.setLastAutoSyncMs(0);
    if (!ref.mounted) return null;
    state = XiaomiSyncState(loaded: true, session: session);
    return syncNow(daysBack: 14);
  }

  Future<SyncResult?> syncNow({int daysBack = 14, bool silent = false}) async {
    if (state.syncing || ref.read(maintenanceProvider)) return null;

    final store = ref.read(xiaomiSessionStoreProvider);
    final session = state.session ?? await store.load();
    if (session == null || !session.isValid) {
      if (!silent && ref.mounted) {
        state = state.copyWith(loaded: true, clearSession: true, lastError: '尚未连接小米运动健康账号');
      }
      return null;
    }

    if (!ref.mounted) return null;
    final boot = await ref.read(appBootstrapProvider.future);
    if (!ref.mounted) return null;
    final current = await store.load();
    if (!ref.mounted || current?.cUserId != session.cUserId) return null;
    final svc = WearableSyncService(boot.database);
    final connector = ref.read(xiaomiConnectorProvider);

    if (!ref.mounted || state.syncing || ref.read(maintenanceProvider)) return null;
    state = XiaomiSyncState(
      loaded: true,
      session: session,
      syncing: true,
      lastSyncMs: state.lastSyncMs,
    );

    final elapsed = Stopwatch()..start();
    DiagnosticLog.instance.record(Operation.xiaomi, Outcome.start);
    try {
      final now = DateTime.now().toUtc();
      final res = await svc.syncConnector(
        profileId: boot.profileId,
        connector: connector,
        accountScope: sha256.convert(utf8.encode(session.cUserId)).toString(),
        startTime: now.subtract(Duration(days: daysBack)),
        endTime: now,
      );
      final doneMs = DateTime.now().millisecondsSinceEpoch;
      if (!res.partial) await store.setLastAutoSyncMs(doneMs);
      final refreshed = await store.load() ?? session;
      if (!ref.mounted) return res;
      state = state.copyWith(
        session: refreshed,
        syncing: false,
        lastSyncMs: res.partial ? state.lastSyncMs : doneMs,
        lastResult: res,
        clearError: true,
      );
      DiagnosticLog.instance.record(
        Operation.xiaomi,
        res.partial ? Outcome.partial : Outcome.ok,
        ms: elapsed.elapsedMilliseconds,
      );
      return res;
    } catch (e) {
      DiagnosticLog.instance.record(
        Operation.xiaomi,
        Outcome.failed,
        error: e,
        ms: elapsed.elapsedMilliseconds,
      );
      if (!ref.mounted) return null;
      state = state.copyWith(syncing: false, lastError: silent ? '自动同步未完成' : e.toString());
      if (!silent) rethrow;
      return null;
    }
  }

  /// 冷启动绕过时间间隔，保留会话、维护状态和同步互斥检查。
  Future<void> maybeAutoSync({bool coldStart = false}) async {
    if (state.syncing || ref.read(maintenanceProvider)) return;
    final store = ref.read(xiaomiSessionStoreProvider);
    final session = await store.load();
    if (session == null || !session.isValid) return;

    final lastMs = await store.getLastAutoSyncMs();
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (!coldStart && nowMs - lastMs < autoSyncMinIntervalMs) {
      if (!ref.mounted) return;
      state = state.copyWith(loaded: true, session: session, lastSyncMs: lastMs);
      return;
    }

    await syncNow(daysBack: 7, silent: true);
  }

  Future<void> disconnect() async {
    if (state.syncing || ref.read(maintenanceProvider)) return;
    final store = ref.read(xiaomiSessionStoreProvider);
    await store.clear();
    if (!ref.mounted) return;
    state = const XiaomiSyncState(loaded: true);
  }
}
