/// 未来对接 Rust 多端同步服务端（axum + sqlx）的抽象契约。
///
/// Phase 1A 仅定义数据结构与接口，不绑定任何网络依赖。
class SyncPushBatch {
  const SyncPushBatch({
    required this.deviceId,
    required this.operations,
  });

  final String deviceId;
  final List<Map<String, Object?>> operations;
}

class SyncConflict {
  const SyncConflict({
    required this.entityTable,
    required this.entityId,
    required this.operationId,
    required this.serverVersion,
    required this.serverPayload,
    required this.reason,
  });

  final String entityTable;
  final String entityId;
  final String operationId;
  final int serverVersion;
  final Map<String, Object?> serverPayload;
  final String reason;
}

class SyncPushResult {
  const SyncPushResult({
    this.acceptedOperationIds = const [],
    this.conflicts = const [],
    this.latestCursor,
  });

  final List<String> acceptedOperationIds;
  final List<SyncConflict> conflicts;
  final String? latestCursor;
}

class SyncPullPage {
  const SyncPullPage({
    required this.changes,
    required this.nextCursor,
    this.hasMore = false,
  });

  final List<Map<String, Object?>> changes;
  final String nextCursor;
  final bool hasMore;
}

abstract interface class SyncClient {
  Future<SyncPushResult> push(SyncPushBatch batch);
  Future<SyncPullPage> pull({String? cursor, int limit = 100});
}
