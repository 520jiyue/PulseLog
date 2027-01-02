import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import 'sleep_workout_models.dart';

/// 睡眠与运动记录仓储。
class SleepWorkoutRepository {
  SleepWorkoutRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<String> recordSleep({
    required String profileId,
    required String sourceId,
    required DateTime startAt,
    required DateTime endAt,
    required int startTzOffsetMinutes,
    required int endTzOffsetMinutes,
    SleepType sleepType = SleepType.main,
    int deepMinutes = 0,
    int lightMinutes = 0,
    int remMinutes = 0,
    int awakeMinutes = 0,
    double? sleepScore,
    String? externalId,
  }) async {
    final totalMinutes = endAt.difference(startAt).inMinutes;
    if (totalMinutes <= 0) {
      throw ArgumentError('醒来时间必须晚于入睡时间');
    }

    return _db.transaction(() async {
      final id = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final startMs = startAt.toUtc().millisecondsSinceEpoch;
      final endMs = endAt.toUtc().millisecondsSinceEpoch;

      await _db
          .into(_db.sleepSessions)
          .insert(
            SleepSessionsCompanion.insert(
              id: id,
              profileId: profileId,
              sourceId: sourceId,
              startAt: startMs,
              endAt: endMs,
              tzOffsetMinutes: startTzOffsetMinutes,
              endOffsetMinutes: endTzOffsetMinutes,
              sleepType: Value(sleepType.code),
              totalMinutes: totalMinutes,
              deepMinutes: Value(deepMinutes),
              lightMinutes: Value(lightMinutes),
              remMinutes: Value(remMinutes),
              awakeMinutes: Value(awakeMinutes),
              sleepScore: Value(sleepScore),
              externalId: Value(externalId),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );
      await _db.enqueueOutbox(
        entityTable: 'sleep_sessions',
        entityId: id,
        operation: SyncOperation.upsert,
        payload: {
          'id': id,
          'profile_id': profileId,
          'source_id': sourceId,
          'start_at': startMs,
          'end_at': endMs,
          'tz_offset_minutes': startTzOffsetMinutes,
          'end_offset_minutes': endTzOffsetMinutes,
          'sleep_type': sleepType.code,
          'total_minutes': totalMinutes,
          'deep_minutes': deepMinutes,
          'light_minutes': lightMinutes,
          'rem_minutes': remMinutes,
          'awake_minutes': awakeMinutes,
          'sleep_score': sleepScore,
          'external_id': externalId,
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );
      return id;
    });
  }

  Future<String> recordWorkout({
    required String profileId,
    required String sourceId,
    required WorkoutActivityType activityType,
    required DateTime startAt,
    required int tzOffsetMinutes,
    required int durationSeconds,
    double? distanceMeters,
    double? caloriesKcal,
    double? avgHr,
    double? maxHr,
    String note = '',
    String? externalId,
    WorkoutRecord? replacing,
  }) async {
    if (durationSeconds <= 0) {
      throw ArgumentError.value(durationSeconds, 'durationSeconds', '运动时长必须大于 0');
    }

    return _db.transaction(() async {
      final id = replacing?.id ?? _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final startMs = startAt.toUtc().millisecondsSinceEpoch;
      final endMs = startMs + durationSeconds * 1000;

      if (replacing != null) {
        final changed =
            await (_db.update(_db.workoutRecords)..where(
                  (t) =>
                      t.id.equals(id) &
                      t.profileId.equals(profileId) &
                      t.sourceId.equals(sourceId) &
                      t.externalId.isNull() &
                      t.deletedAt.isNull() &
                      t.updatedAt.equals(replacing.updatedAt),
                ))
                .write(
                  WorkoutRecordsCompanion(
                    activityType: Value(activityType.code),
                    startAt: Value(startMs),
                    endAt: Value(endMs),
                    tzOffsetMinutes: Value(tzOffsetMinutes),
                    durationSeconds: Value(durationSeconds),
                    distanceMeters: Value(distanceMeters),
                    caloriesKcal: Value(caloriesKcal),
                    avgHr: Value(avgHr),
                    maxHr: Value(maxHr),
                    note: Value(note.trim()),
                    updatedAt: Value(now),
                    deviceId: Value(deviceId),
                  ),
                );
        if (changed != 1) throw StateError('运动记录已变化，请重新打开');
      } else {
        await _db
            .into(_db.workoutRecords)
            .insert(
              WorkoutRecordsCompanion.insert(
                id: id,
                profileId: profileId,
                sourceId: sourceId,
                activityType: activityType.code,
                startAt: startMs,
                endAt: Value(endMs),
                tzOffsetMinutes: tzOffsetMinutes,
                durationSeconds: durationSeconds,
                distanceMeters: Value(distanceMeters),
                caloriesKcal: Value(caloriesKcal),
                avgHr: Value(avgHr),
                maxHr: Value(maxHr),
                note: Value(note.trim()),
                externalId: Value(externalId),
                createdAt: now,
                updatedAt: now,
                deviceId: deviceId,
              ),
            );
      }
      await _db.enqueueOutbox(
        entityTable: 'workout_records',
        entityId: id,
        operation: SyncOperation.upsert,
        baseVersion: replacing?.syncVersion ?? 0,
        payload: {
          'id': id,
          'profile_id': profileId,
          'source_id': sourceId,
          'activity_type': activityType.code,
          'start_at': startMs,
          'end_at': endMs,
          'tz_offset_minutes': tzOffsetMinutes,
          'duration_seconds': durationSeconds,
          'distance_meters': distanceMeters,
          'calories_kcal': caloriesKcal,
          'avg_hr': avgHr,
          'max_hr': maxHr,
          'note': note.trim(),
          'external_id': externalId,
          'created_at': replacing?.createdAt ?? now,
          'updated_at': now,
          'sync_version': replacing?.syncVersion ?? 0,
          'device_id': deviceId,
        },
      );
      return id;
    });
  }

  Expression<bool> _inWeek(Expression<int> local, DateTime day) {
    final end = DateTime.utc(day.year, day.month, day.day + 1).millisecondsSinceEpoch;
    return local.isBiggerOrEqualValue(end - 7 * Duration.millisecondsPerDay) &
        local.isSmallerThanValue(end);
  }

  Stream<List<SleepSession>> watchSleep(String profileId, {DateTime? weekEnd}) {
    final query = _db.select(_db.sleepSessions)
      ..where(
        (t) =>
            t.profileId.equals(profileId) &
            t.deletedAt.isNull() &
            _db.personalSource(t.sourceId, profileId),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.endAt)]);
    if (weekEnd != null) {
      query.where(
        (t) =>
            _inWeek(const CustomExpression<int>('(end_at + end_offset_minutes * 60000)'), weekEnd),
      );
    }
    return query.watch();
  }

  Stream<List<WorkoutRecord>> watchWorkouts(String profileId, {DateTime? weekEnd}) {
    final query = _db.select(_db.workoutRecords)
      ..where(
        (t) =>
            t.profileId.equals(profileId) &
            t.deletedAt.isNull() &
            _db.personalSource(t.sourceId, profileId),
      )
      ..orderBy([(t) => OrderingTerm.desc(t.startAt)]);
    if (weekEnd != null) {
      query.where(
        (t) =>
            _inWeek(const CustomExpression<int>('(start_at + tz_offset_minutes * 60000)'), weekEnd),
      );
    }
    return query.watch();
  }

  Future<void> softDeleteSleep(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.sleepSessions,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.sleepSessions)..where((t) => t.id.equals(id))).write(
        SleepSessionsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'sleep_sessions',
        entityId: id,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {'id': id, 'deleted_at': now, 'updated_at': now, 'device_id': deviceId},
      );
    });
  }

  Future<void> softDeleteWorkout(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.workoutRecords,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.workoutRecords)..where((t) => t.id.equals(id))).write(
        WorkoutRecordsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'workout_records',
        entityId: id,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {'id': id, 'deleted_at': now, 'updated_at': now, 'device_id': deviceId},
      );
    });
  }

  Future<void> restoreSleep(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.sleepSessions,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.sleepSessions)..where((t) => t.id.equals(id))).write(
        SleepSessionsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'sleep_sessions',
        entityId: id,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': id,
          'profile_id': existing.profileId,
          'source_id': existing.sourceId,
          'start_at': existing.startAt,
          'end_at': existing.endAt,
          'tz_offset_minutes': existing.tzOffsetMinutes,
          'end_offset_minutes': existing.endOffsetMinutes,
          'sleep_type': existing.sleepType,
          'total_minutes': existing.totalMinutes,
          'deep_minutes': existing.deepMinutes,
          'light_minutes': existing.lightMinutes,
          'rem_minutes': existing.remMinutes,
          'awake_minutes': existing.awakeMinutes,
          'sleep_score': existing.sleepScore,
          'stages_json': existing.stagesJson,
          'external_id': existing.externalId,
          'created_at': existing.createdAt,
          'updated_at': now,
          'deleted_at': null,
          'sync_version': existing.syncVersion,
          'device_id': deviceId,
        },
      );
    });
  }

  Future<void> restoreWorkout(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.workoutRecords,
      )..where((t) => t.id.equals(id) & t.deletedAt.isNotNull())).getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      await (_db.update(_db.workoutRecords)..where((t) => t.id.equals(id))).write(
        WorkoutRecordsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'workout_records',
        entityId: id,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': id,
          'profile_id': existing.profileId,
          'source_id': existing.sourceId,
          'activity_type': existing.activityType,
          'start_at': existing.startAt,
          'end_at': existing.endAt,
          'tz_offset_minutes': existing.tzOffsetMinutes,
          'duration_seconds': existing.durationSeconds,
          'distance_meters': existing.distanceMeters,
          'calories_kcal': existing.caloriesKcal,
          'avg_hr': existing.avgHr,
          'max_hr': existing.maxHr,
          'note': existing.note,
          'external_id': existing.externalId,
          'created_at': existing.createdAt,
          'updated_at': now,
          'deleted_at': null,
          'sync_version': existing.syncVersion,
          'device_id': deviceId,
        },
      );
    });
  }
}
