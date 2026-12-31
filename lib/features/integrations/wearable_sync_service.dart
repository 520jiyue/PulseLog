import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/database/default_metrics.dart';
import 'wearable_connector.dart';

/// 单次同步/导入结果摘要。
class SyncResult {
  const SyncResult({
    required this.sourceId,
    required this.providerKey,
    this.vitalsInserted = 0,
    this.vitalsSkipped = 0,
    this.sleepInserted = 0,
    this.sleepSkipped = 0,
    this.workoutsInserted = 0,
    this.workoutsSkipped = 0,
    this.deletedCount = 0,
    this.updated = 0,
    this.partial = false,
    this.needsReview = 0,
    this.coverage = const {},
  });

  final String sourceId;
  final String providerKey;
  final int vitalsInserted;
  final int vitalsSkipped;
  final int sleepInserted;
  final int sleepSkipped;
  final int workoutsInserted;
  final int workoutsSkipped;
  final int deletedCount;
  final int updated;
  final bool partial;
  final int needsReview;
  final Map<String, int> coverage;

  int get totalInserted => vitalsInserted + sleepInserted + workoutsInserted;
  int get totalSkipped => vitalsSkipped + sleepSkipped + workoutsSkipped;
}

/// 穿戴与健康文件统一入库服务（幂等去重 + 跨时区保留 + 游标状态 + outbox 联动）。
class WearableSyncService {
  WearableSyncService(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  /// 确保来源元数据行存在，并返回其 `sourceId`。
  Future<String> ensureDataSource({
    required String profileId,
    required String providerKey,
    required String displayName,
    int priority = 120,
  }) async {
    final existing =
        await (_db.select(_db.dataSources)..where(
              (t) =>
                  t.profileId.equals(profileId) &
                  t.providerKey.equals(providerKey) &
                  t.deletedAt.isNull(),
            ))
            .getSingleOrNull();
    if (existing != null) return existing.id;

    final id = _uuid.v4();
    final now = _db.nowMs();
    final deviceId = await _db.getOrCreateDeviceId();

    await _db.transaction(() async {
      await _db
          .into(_db.dataSources)
          .insert(
            DataSourcesCompanion.insert(
              id: id,
              profileId: profileId,
              providerKey: providerKey,
              displayName: displayName,
              priority: Value(priority),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );
      await _db.enqueueOutbox(
        entityTable: 'data_sources',
        entityId: id,
        operation: SyncOperation.upsert,
        payload: {
          'id': id,
          'profile_id': profileId,
          'provider_key': providerKey,
          'display_name': displayName,
          'priority': priority,
          'config_json': '{}',
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );
    });
    return id;
  }

  /// 执行一个 [WearableConnector] 的增量同步循环。
  Future<SyncResult> syncConnector({
    required String profileId,
    required WearableConnector connector,
    String? accountScope,
    DateTime? startTime,
    DateTime? endTime,
  }) async {
    final sourceId = await ensureDataSource(
      profileId: profileId,
      providerKey: accountScope == null
          ? connector.providerKey
          : '${connector.providerKey}:$accountScope',
      displayName: connector.displayName,
    );

    final stateRow = await (_db.select(
      _db.sourceSyncStates,
    )..where((t) => t.sourceId.equals(sourceId) & t.recordType.equals('all'))).getSingleOrNull();

    await _upsertSyncState(
      sourceId: sourceId,
      recordType: 'all',
      status: 'syncing',
      lastSyncAt: stateRow?.lastSyncAt,
      cursor: stateRow?.lastSyncCursor,
    );

    String? cursor = stateRow?.lastSyncCursor;
    try {
      var vIns = 0;
      var vSkip = 0;
      var sIns = 0;
      var sSkip = 0;
      var wIns = 0;
      var wSkip = 0;
      var delCnt = 0;

      final coverage = <String, int>{};
      var hasMore = true;
      var guard = 0;
      var updated = 0;
      var needsReview = 0;

      while (hasMore && guard < 20) {
        guard++;
        final batch = await connector.fetchSince(
          cursor: cursor,
          startTime: startTime,
          endTime: endTime,
        );
        final r = await ingestBatch(
          profileId: profileId,
          sourceId: sourceId,
          providerKey: connector.providerKey,
          batch: batch,
        );
        for (final entry in batch.coverage.entries) {
          coverage[entry.key] = (coverage[entry.key] ?? 0) + entry.value;
        }
        vIns += r.vitalsInserted;
        vSkip += r.vitalsSkipped;
        sIns += r.sleepInserted;
        sSkip += r.sleepSkipped;
        wIns += r.workoutsInserted;
        wSkip += r.workoutsSkipped;
        delCnt += r.deletedCount;
        updated += r.updated;
        needsReview += r.needsReview;

        cursor = batch.nextCursor ?? cursor;
        hasMore = batch.hasMore;
        if (hasMore) {
          if (cursor == null) throw StateError('同步未完成，缺少续传位置');
          await _upsertSyncState(
            sourceId: sourceId,
            recordType: 'all',
            status: 'partial',
            cursor: cursor,
            lastSyncAt: stateRow?.lastSyncAt,
          );
        }
      }

      await _upsertSyncState(
        sourceId: sourceId,
        recordType: 'all',
        status: hasMore ? 'partial' : 'idle',
        cursor: cursor,
        lastSyncAt: hasMore ? stateRow?.lastSyncAt : _db.nowMs(),
      );

      return SyncResult(
        sourceId: sourceId,
        providerKey: connector.providerKey,
        vitalsInserted: vIns,
        vitalsSkipped: vSkip,
        sleepInserted: sIns,
        sleepSkipped: sSkip,
        workoutsInserted: wIns,
        workoutsSkipped: wSkip,
        deletedCount: delCnt,
        updated: updated,
        needsReview: needsReview,
        partial: hasMore,
        coverage: Map.unmodifiable(coverage),
      );
    } catch (e) {
      await _upsertSyncState(
        sourceId: sourceId,
        recordType: 'all',
        status: cursor != stateRow?.lastSyncCursor ? 'partial' : 'error',
        cursor: cursor,
        lastSyncAt: stateRow?.lastSyncAt,
        lastError: e.toString(),
      );
      rethrow;
    }
  }

  /// 将一批标准化穿戴数据幂等写入本地数据库（基于 `sourceId + externalId` 去重）。
  Future<SyncResult> ingestBatch({
    required String profileId,
    required String sourceId,
    required String providerKey,
    required SyncBatch batch,
  }) async {
    var vIns = 0;
    var vSkip = 0;
    var sIns = 0;
    var sSkip = 0;
    var wIns = 0;
    var wSkip = 0;
    var delCnt = 0;

    final isXiaomi = providerKey == 'xiaomi_mi_fitness';
    var updated = 0;
    var needsReview = 0;
    final metricCodes = {for (final m in defaultMetricDefinitions()) m.code.value};

    await _db.transaction(() async {
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      // 1. 体征记录（幂等）
      for (final v in batch.vitals) {
        if (!metricCodes.contains(v.metricType)) {
          vSkip++;
          continue;
        }
        final dup =
            await (_db.select(_db.vitalRecords)..where(
                  (t) =>
                      t.sourceId.equals(sourceId) &
                      t.externalId.equals(v.externalId) &
                      t.metricType.equals(v.metricType),
                ))
                .getSingleOrNull();
        if (dup != null &&
            (!isXiaomi ||
                (dup.deletedAt == null &&
                    dup.valueNum == v.value &&
                    dup.unit == v.unit &&
                    dup.recordedAt == v.recordedAt.millisecondsSinceEpoch &&
                    dup.tzOffsetMinutes == v.tzOffsetMinutes))) {
          vSkip++;
          continue;
        }

        final id = dup?.id ?? _uuid.v4();
        final recordedMs = v.recordedAt.toUtc().millisecondsSinceEpoch;
        await _db
            .into(_db.vitalRecords)
            .insertOnConflictUpdate(
              VitalRecordsCompanion.insert(
                id: id,
                profileId: profileId,
                sourceId: sourceId,
                metricType: v.metricType,
                valueNum: v.value,
                unit: v.unit,
                recordedAt: recordedMs,
                tzOffsetMinutes: v.tzOffsetMinutes,
                externalId: Value(v.externalId),
                createdAt: dup?.createdAt ?? now,
                deletedAt: const Value(null),
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
        await _db.enqueueOutbox(
          entityTable: 'vital_records',
          entityId: id,
          operation: SyncOperation.upsert,
          baseVersion: dup?.syncVersion ?? 0,
          payload: {
            'id': id,
            'profile_id': profileId,
            'source_id': sourceId,
            'metric_type': v.metricType,
            'value_num': v.value,
            'unit': v.unit,
            'recorded_at': recordedMs,
            'tz_offset_minutes': v.tzOffsetMinutes,
            'external_id': v.externalId,
            'created_at': dup?.createdAt ?? now,
            'updated_at': now,
            'sync_version': dup?.syncVersion ?? 0,
            'device_id': deviceId,
          },
        );
        if (dup != null) {
          updated++;
        } else {
          vIns++;
        }
      }

      // 2. 睡眠记录（幂等 + 双时区偏移保留）
      for (final s in batch.sleepSessions) {
        final dup =
            await (_db.select(_db.sleepSessions)..where(
                  (t) =>
                      t.sourceId.equals(sourceId) &
                      t.externalId.equals(s.externalId) &
                      t.profileId.equals(profileId),
                ))
                .getSingleOrNull();
        if (dup != null &&
            (!isXiaomi ||
                (dup.deletedAt == null &&
                    dup.startAt == s.startAt.millisecondsSinceEpoch &&
                    dup.endAt == s.endAt.millisecondsSinceEpoch &&
                    dup.tzOffsetMinutes == s.startTzOffsetMinutes &&
                    dup.endOffsetMinutes == s.endTzOffsetMinutes &&
                    dup.sleepType == (s.isNap ? "nap" : "main") &&
                    dup.deepMinutes == s.deepMinutes &&
                    dup.lightMinutes == s.lightMinutes &&
                    dup.remMinutes == s.remMinutes &&
                    dup.awakeMinutes == s.awakeMinutes &&
                    (s.stagesJson == null || dup.stagesJson == s.stagesJson) &&
                    dup.sleepScore == s.sleepScore))) {
          sSkip++;
          continue;
        }

        final id = dup?.id ?? _uuid.v4();
        final startMs = s.startAt.toUtc().millisecondsSinceEpoch;
        final endMs = s.endAt.toUtc().millisecondsSinceEpoch;
        final totalMin = ((endMs - startMs) ~/ 60000).clamp(1, 1440);
        final sleepType = s.isNap ? 'nap' : 'main';

        if (isXiaomi && dup == null) {
          final overlap =
              await (_db.select(_db.sleepSessions)
                    ..where(
                      (t) =>
                          t.profileId.equals(profileId) &
                          t.sourceId.equals(sourceId) &
                          t.deletedAt.isNull() &
                          t.sleepType.equals(sleepType) &
                          t.startAt.isSmallerThanValue(endMs) &
                          t.endAt.isBiggerThanValue(startMs),
                    )
                    ..limit(1))
                  .getSingleOrNull();
          // 外部标识不同，时间重叠不能证明是同一条。保留两份并提醒核对。
          if (overlap != null) needsReview++;
        }

        await _db
            .into(_db.sleepSessions)
            .insertOnConflictUpdate(
              SleepSessionsCompanion.insert(
                id: id,
                profileId: profileId,
                sourceId: sourceId,
                startAt: startMs,
                endAt: endMs,
                tzOffsetMinutes: s.startTzOffsetMinutes,
                endOffsetMinutes: s.endTzOffsetMinutes,
                sleepType: Value(sleepType),
                totalMinutes: totalMin,
                deepMinutes: Value(s.deepMinutes),
                lightMinutes: Value(s.lightMinutes),
                remMinutes: Value(s.remMinutes),
                awakeMinutes: Value(s.awakeMinutes),
                sleepScore: Value(s.sleepScore),
                stagesJson: Value(s.stagesJson ?? dup?.stagesJson),
                externalId: Value(s.externalId),
                createdAt: dup?.createdAt ?? now,
                deletedAt: const Value(null),
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
        await _db.enqueueOutbox(
          entityTable: 'sleep_sessions',
          entityId: id,
          operation: SyncOperation.upsert,
          baseVersion: dup?.syncVersion ?? 0,
          payload: {
            'id': id,
            'profile_id': profileId,
            'source_id': sourceId,
            'start_at': startMs,
            'end_at': endMs,
            'tz_offset_minutes': s.startTzOffsetMinutes,
            'end_offset_minutes': s.endTzOffsetMinutes,
            'sleep_type': sleepType,
            'total_minutes': totalMin,
            'deep_minutes': s.deepMinutes,
            'light_minutes': s.lightMinutes,
            'rem_minutes': s.remMinutes,
            'awake_minutes': s.awakeMinutes,
            'sleep_score': s.sleepScore,
            'stages_json': s.stagesJson ?? dup?.stagesJson,
            'external_id': s.externalId,
            'created_at': dup?.createdAt ?? now,
            'updated_at': now,
            'sync_version': dup?.syncVersion ?? 0,
            'device_id': deviceId,
          },
        );
        if (dup != null) {
          updated++;
        } else {
          sIns++;
        }
      }

      // 3. 运动记录（幂等）
      for (final w in batch.workouts) {
        final dup =
            await (_db.select(_db.workoutRecords)..where(
                  (t) =>
                      t.sourceId.equals(sourceId) &
                      t.externalId.equals(w.externalId) &
                      t.profileId.equals(profileId),
                ))
                .getSingleOrNull();
        if (dup != null &&
            (!isXiaomi ||
                (dup.deletedAt == null &&
                    dup.startAt == w.startAt.millisecondsSinceEpoch &&
                    dup.activityType == w.activityType &&
                    dup.durationSeconds == w.durationSeconds &&
                    dup.tzOffsetMinutes == w.tzOffsetMinutes &&
                    dup.distanceMeters == w.distanceMeters &&
                    dup.caloriesKcal == w.caloriesKcal &&
                    dup.maxHr == w.maxHr &&
                    dup.avgHr == w.avgHr))) {
          wSkip++;
          continue;
        }

        final id = dup?.id ?? _uuid.v4();
        final startMs = w.startAt.toUtc().millisecondsSinceEpoch;
        final endMs = startMs + w.durationSeconds * 1000;

        if (isXiaomi && dup == null) {
          final overlap =
              await (_db.select(_db.workoutRecords)
                    ..where(
                      (t) =>
                          t.profileId.equals(profileId) &
                          t.sourceId.equals(sourceId) &
                          t.deletedAt.isNull() &
                          t.activityType.equals(w.activityType) &
                          t.startAt.isSmallerThanValue(endMs) &
                          t.endAt.isBiggerThanValue(startMs),
                    )
                    ..limit(1))
                  .getSingleOrNull();
          // 外部标识不同，时间重叠不能证明是同一条。保留两份并提醒核对。
          if (overlap != null) needsReview++;
        }

        await _db
            .into(_db.workoutRecords)
            .insertOnConflictUpdate(
              WorkoutRecordsCompanion.insert(
                id: id,
                profileId: profileId,
                sourceId: sourceId,
                activityType: w.activityType,
                startAt: startMs,
                endAt: Value(endMs),
                tzOffsetMinutes: w.tzOffsetMinutes,
                durationSeconds: w.durationSeconds,
                distanceMeters: Value(w.distanceMeters),
                caloriesKcal: Value(w.caloriesKcal),
                avgHr: Value(w.avgHr),
                maxHr: Value(w.maxHr),
                externalId: Value(w.externalId),
                createdAt: dup?.createdAt ?? now,
                deletedAt: const Value(null),
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
        await _db.enqueueOutbox(
          entityTable: 'workout_records',
          entityId: id,
          operation: SyncOperation.upsert,
          baseVersion: dup?.syncVersion ?? 0,
          payload: {
            'id': id,
            'profile_id': profileId,
            'source_id': sourceId,
            'activity_type': w.activityType,
            'start_at': startMs,
            'end_at': endMs,
            'tz_offset_minutes': w.tzOffsetMinutes,
            'duration_seconds': w.durationSeconds,
            'distance_meters': w.distanceMeters,
            'calories_kcal': w.caloriesKcal,
            'avg_hr': w.avgHr,
            'max_hr': w.maxHr,
            'external_id': w.externalId,
            'created_at': dup?.createdAt ?? now,
            'updated_at': now,
            'sync_version': dup?.syncVersion ?? 0,
            'device_id': deviceId,
          },
        );
        if (dup != null) {
          updated++;
        } else {
          wIns++;
        }
      }

      // 4. 处理远端删除 ID（软删 + 写入 outbox）
      for (final extId in batch.deletedExternalIds) {
        for (final r
            in await (_db.select(_db.vitalRecords)..where(
                  (t) =>
                      t.sourceId.equals(sourceId) &
                      t.externalId.equals(extId) &
                      t.deletedAt.isNull(),
                ))
                .get()) {
          await (_db.update(_db.vitalRecords)..where((t) => t.id.equals(r.id))).write(
            VitalRecordsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
              deviceId: Value(deviceId),
            ),
          );
          await _db.enqueueOutbox(
            entityTable: 'vital_records',
            entityId: r.id,
            operation: SyncOperation.delete,
            baseVersion: r.syncVersion,
            payload: {'id': r.id, 'deleted_at': now, 'updated_at': now, 'device_id': deviceId},
          );
          delCnt++;
        }

        for (final s
            in await (_db.select(_db.sleepSessions)..where(
                  (t) =>
                      t.sourceId.equals(sourceId) &
                      t.externalId.equals(extId) &
                      t.deletedAt.isNull(),
                ))
                .get()) {
          await (_db.update(_db.sleepSessions)..where((t) => t.id.equals(s.id))).write(
            SleepSessionsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
              deviceId: Value(deviceId),
            ),
          );
          await _db.enqueueOutbox(
            entityTable: 'sleep_sessions',
            entityId: s.id,
            operation: SyncOperation.delete,
            baseVersion: s.syncVersion,
            payload: {'id': s.id, 'deleted_at': now, 'updated_at': now, 'device_id': deviceId},
          );
          delCnt++;
        }

        for (final w
            in await (_db.select(_db.workoutRecords)..where(
                  (t) =>
                      t.sourceId.equals(sourceId) &
                      t.externalId.equals(extId) &
                      t.deletedAt.isNull(),
                ))
                .get()) {
          await (_db.update(_db.workoutRecords)..where((t) => t.id.equals(w.id))).write(
            WorkoutRecordsCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
              deviceId: Value(deviceId),
            ),
          );
          await _db.enqueueOutbox(
            entityTable: 'workout_records',
            entityId: w.id,
            operation: SyncOperation.delete,
            baseVersion: w.syncVersion,
            payload: {'id': w.id, 'deleted_at': now, 'updated_at': now, 'device_id': deviceId},
          );
          delCnt++;
        }
      }
    });

    return SyncResult(
      sourceId: sourceId,
      providerKey: providerKey,
      vitalsInserted: vIns,
      vitalsSkipped: vSkip,
      sleepInserted: sIns,
      sleepSkipped: sSkip,
      workoutsInserted: wIns,
      workoutsSkipped: wSkip,
      deletedCount: delCnt,
      updated: updated,
      needsReview: needsReview,
    );
  }

  /// 更新导入型数据源的本地同步时间戳。
  Future<void> markFileImportSynced(String sourceId) => _upsertSyncState(
    sourceId: sourceId,
    recordType: 'all',
    status: 'idle',
    lastSyncAt: _db.nowMs(),
  );

  Stream<List<DataSource>> watchDataSources(String profileId) {
    return (_db.select(_db.dataSources)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.priority)]))
        .watch();
  }

  Stream<List<SourceSyncState>> watchSyncStates() {
    return _db.select(_db.sourceSyncStates).watch();
  }

  Future<void> _upsertSyncState({
    required String sourceId,
    required String recordType,
    required String status,
    String? cursor,
    int? lastSyncAt,
    String? lastError,
  }) async {
    await _db
        .into(_db.sourceSyncStates)
        .insert(
          SourceSyncStatesCompanion.insert(
            sourceId: sourceId,
            recordType: recordType,
            lastSyncCursor: Value(cursor),
            lastSyncAt: Value(lastSyncAt),
            status: Value(status),
            lastError: Value(lastError),
          ),
          mode: InsertMode.insertOrReplace,
        );
  }
}
