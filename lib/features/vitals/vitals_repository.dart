import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import 'vital_models.dart';

/// 基础体征仓储。
///
/// - 所有写操作在单事务内原子写入 `sync_outbox`。
/// - 血压通过 `measurementGroupId` 绑定收缩压与舒张压。
/// - 手录记录 `externalId` 为 null，允许同一时刻多条手录。
class VitalsRepository {
  VitalsRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<String> recordVital({
    required String profileId,
    required String sourceId,
    required String metricType,
    required double value,
    required String unit,
    required DateTime recordedAt,
    required int tzOffsetMinutes,
    Map<String, Object?>? context,
    String note = '',
    String? externalId,
  }) async {
    return _db.transaction(() async {
      final id = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final recordedMs = recordedAt.toUtc().millisecondsSinceEpoch;
      final contextJson = context == null ? null : jsonEncode(context);

      await _db
          .into(_db.vitalRecords)
          .insert(
            VitalRecordsCompanion.insert(
              id: id,
              profileId: profileId,
              sourceId: sourceId,
              metricType: metricType,
              valueNum: value,
              unit: unit,
              recordedAt: recordedMs,
              tzOffsetMinutes: tzOffsetMinutes,
              contextJson: Value(contextJson),
              externalId: Value(externalId),
              note: Value(note.trim()),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );

      await _db.enqueueOutbox(
        entityTable: 'vital_records',
        entityId: id,
        operation: SyncOperation.upsert,
        payload: {
          'id': id,
          'profile_id': profileId,
          'source_id': sourceId,
          'metric_type': metricType,
          'value_num': value,
          'unit': unit,
          'recorded_at': recordedMs,
          'tz_offset_minutes': tzOffsetMinutes,
          'context_json': contextJson,
          'external_id': externalId,
          'note': note.trim(),
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );
      return id;
    });
  }

  /// 一次补记共享时间和手动来源。外层事务同时保护读数和对应的 outbox。
  Future<void> recordManualReadings({
    required String profileId,
    required String manualSourceId,
    required Map<VitalMetricKind, double> readings,
    required DateTime localTime,
  }) async {
    if (readings.isEmpty) throw ArgumentError('请填写至少一项');
    await _db.transaction(() async {
      for (final entry in readings.entries) {
        final kind = entry.key;
        final value = entry.value;
        if (!value.isFinite ||
            value <= 0 ||
            (kind == VitalMetricKind.spo2 && value > 100) ||
            kind == VitalMetricKind.bloodPressure ||
            kind == VitalMetricKind.bmi) {
          throw ArgumentError('请检查${kind.label}');
        }
        await recordVital(
          profileId: profileId,
          sourceId: manualSourceId,
          metricType: kind.code,
          value: value,
          unit: kind.unit,
          recordedAt: localTime.toUtc(),
          tzOffsetMinutes: localTime.timeZoneOffset.inMinutes,
        );
      }
    });
  }

  /// 成组记录血压（收缩压 + 舒张压共享同一个 `measurementGroupId`）。
  Future<String> recordBloodPressure({
    required String profileId,
    required String sourceId,
    required double systolic,
    required double diastolic,
    required DateTime recordedAt,
    required int tzOffsetMinutes,
    String note = '',
  }) async {
    return _db.transaction(() async {
      final groupId = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final recordedMs = recordedAt.toUtc().millisecondsSinceEpoch;

      for (final pair in [('systolic_bp', systolic), ('diastolic_bp', diastolic)]) {
        final id = _uuid.v4();
        await _db
            .into(_db.vitalRecords)
            .insert(
              VitalRecordsCompanion.insert(
                id: id,
                profileId: profileId,
                sourceId: sourceId,
                measurementGroupId: Value(groupId),
                metricType: pair.$1,
                valueNum: pair.$2,
                unit: 'mmHg',
                recordedAt: recordedMs,
                tzOffsetMinutes: tzOffsetMinutes,
                note: Value(note.trim()),
                createdAt: now,
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
        await _db.enqueueOutbox(
          entityTable: 'vital_records',
          entityId: id,
          operation: SyncOperation.upsert,
          payload: {
            'id': id,
            'profile_id': profileId,
            'source_id': sourceId,
            'measurement_group_id': groupId,
            'metric_type': pair.$1,
            'value_num': pair.$2,
            'unit': 'mmHg',
            'recorded_at': recordedMs,
            'tz_offset_minutes': tzOffsetMinutes,
            'note': note.trim(),
            'created_at': now,
            'updated_at': now,
            'sync_version': 0,
            'device_id': deviceId,
          },
        );
      }
      return groupId;
    });
  }

  // 与 idx_vital_records_local 的表达式保持一致。跨时区时按记录地日历归日。
  static const _localMs = CustomExpression<int>('(recorded_at + tz_offset_minutes * 60000)');

  SimpleSelectStatement<$VitalRecordsTable, VitalRecord> _active(String profileId) =>
      _db.select(_db.vitalRecords)..where(
        (t) =>
            t.profileId.equals(profileId) &
            t.deletedAt.isNull() &
            _db.personalSource(t.sourceId, profileId),
      );

  Stream<List<VitalRecord>> watchAllVitals(String profileId, {int? limit}) {
    final query = _active(profileId)
      ..orderBy([
        (t) => OrderingTerm.desc(t.recordedAt),
        (t) => OrderingTerm.asc(t.measurementGroupId),
      ]);
    if (limit != null) query.limit(limit);
    return query.watch();
  }

  /// 按有记录的自然日取完整样本。先截取原始行会漏掉同日早些时候的测量。
  Stream<List<VitalRecord>> watchRecentDays(String profileId, {int days = 7}) {
    assert(days > 0);
    final t = _db.vitalRecords;
    const midnight = CustomExpression<int>(
      "strftime('%s', (recorded_at + tz_offset_minutes * 60000) / 1000.0, "
      "'unixepoch', 'start of day') * 1000",
    );
    // 按本地时间索引倒序找第 N 个不同的日期，不扫描或加载整份历史。
    final oldest = _db.selectOnly(t, distinct: true)
      ..addColumns([midnight])
      ..where(
        t.profileId.equals(profileId) &
            t.deletedAt.isNull() &
            _db.personalSource(t.sourceId, profileId),
      )
      ..orderBy([OrderingTerm.desc(_localMs)])
      ..limit(1, offset: days - 1);
    final since = coalesce<int>([
      subqueryExpression<int>(oldest),
      const Constant(-8640000000000000),
    ]);
    return (_active(profileId)
          ..where((_) => _localMs.isBiggerOrEqual(since))
          ..orderBy([(t) => OrderingTerm.desc(_localMs), (t) => OrderingTerm.desc(t.id)]))
        .watch();
  }

  Stream<List<VitalRecord>> watchTimeline(String profileId, {DateTime? day, int? limit}) {
    final query = _active(profileId);
    if (day != null) {
      final start = DateTime.utc(day.year, day.month, day.day).millisecondsSinceEpoch;
      query.where(
        (t) =>
            _localMs.isBiggerOrEqualValue(start) &
            _localMs.isSmallerThanValue(start + Duration.millisecondsPerDay),
      );
    }
    query.orderBy([(t) => OrderingTerm.desc(_localMs)]);
    if (limit != null) query.limit(limit);
    return query.watch();
  }

  Stream<List<VitalRecord>> watchWeightTrend(String profileId, DateTime through) {
    final end = DateTime.utc(through.year, through.month, through.day + 1).millisecondsSinceEpoch;
    return (_active(profileId)
          // 将时差移到右侧，避免 SQLite 选择全指标的日期索引再排序。
          ..where(
            (t) =>
                t.metricType.equals('weight') &
                t.recordedAt.isSmallerThan(
                  Variable(end) - t.tzOffsetMinutes * const Constant(60000),
                ),
          )
          ..orderBy([(t) => OrderingTerm.desc(t.recordedAt)])
          ..limit(30))
        .watch();
  }

  Stream<List<VitalRecord>> watchMetric(String profileId, VitalMetricKind metric, int? since) {
    final query = _active(profileId);
    final types = switch (metric) {
      VitalMetricKind.bloodPressure => ['systolic_bp', 'diastolic_bp'],
      VitalMetricKind.bmi => ['height', 'weight'],
      _ => [metric.code],
    };
    query.where((t) => t.metricType.isIn(types));
    if (since != null) {
      // 历史 BMI 仍需窗口开始前最后一次可用的身高。
      query.where(
        (t) => metric == VitalMetricKind.bmi
            ? t.metricType.equals('height') | t.recordedAt.isBiggerOrEqualValue(since)
            : t.recordedAt.isBiggerOrEqualValue(since),
      );
    }
    query.orderBy([(t) => OrderingTerm.desc(t.recordedAt)]);
    return query.watch();
  }

  /// 软删除单条体征记录。
  Future<void> softDeleteVital(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.vitalRecords,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.vitalRecords)..where((t) => t.id.equals(id))).write(
        VitalRecordsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'vital_records',
        entityId: id,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {'id': id, 'deleted_at': now, 'updated_at': now, 'device_id': deviceId},
      );
    });
  }

  /// 软删除整组血压记录。
  Future<void> softDeleteBloodPressureGroup(String groupId) async {
    await _db.transaction(() async {
      final rows = await (_db.select(
        _db.vitalRecords,
      )..where((t) => t.measurementGroupId.equals(groupId) & t.deletedAt.isNull())).get();
      if (rows.isEmpty) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      for (final r in rows) {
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
      }
    });
  }

  /// 撤销软删除单条体征记录。
  Future<void> restoreVital(String id) async {
    await _db.transaction(() async {
      final r = await (_db.select(
        _db.vitalRecords,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).getSingleOrNull();
      if (r == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.vitalRecords)..where((t) => t.id.equals(id))).write(
        VitalRecordsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'vital_records',
        entityId: id,
        operation: SyncOperation.upsert,
        baseVersion: r.syncVersion,
        payload: {
          'id': r.id,
          'profile_id': r.profileId,
          'source_id': r.sourceId,
          'measurement_group_id': r.measurementGroupId,
          'metric_type': r.metricType,
          'value_num': r.valueNum,
          'unit': r.unit,
          'recorded_at': r.recordedAt,
          'tz_offset_minutes': r.tzOffsetMinutes,
          'note': r.note,
          'created_at': r.createdAt,
          'updated_at': now,
          'deleted_at': null,
          'sync_version': r.syncVersion,
          'device_id': deviceId,
        },
      );
    });
  }

  /// 撤销软删除整组血压记录。
  Future<void> restoreBloodPressureGroup(String groupId) async {
    await _db.transaction(() async {
      final rows = await (_db.select(
        _db.vitalRecords,
      )..where((t) => t.measurementGroupId.equals(groupId) & t.deletedAt.isNotNull())).get();
      if (rows.isEmpty) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      for (final r in rows) {
        await (_db.update(_db.vitalRecords)..where((t) => t.id.equals(r.id))).write(
          VitalRecordsCompanion(
            deletedAt: const Value(null),
            updatedAt: Value(now),
            deviceId: Value(deviceId),
          ),
        );
        await _db.enqueueOutbox(
          entityTable: 'vital_records',
          entityId: r.id,
          operation: SyncOperation.upsert,
          baseVersion: r.syncVersion,
          payload: {
            'id': r.id,
            'profile_id': r.profileId,
            'source_id': r.sourceId,
            'measurement_group_id': r.measurementGroupId,
            'metric_type': r.metricType,
            'value_num': r.valueNum,
            'unit': r.unit,
            'recorded_at': r.recordedAt,
            'tz_offset_minutes': r.tzOffsetMinutes,
            'note': r.note,
            'created_at': r.createdAt,
            'updated_at': now,
            'deleted_at': null,
            'sync_version': r.syncVersion,
            'device_id': deviceId,
          },
        );
      }
    });
  }
}
