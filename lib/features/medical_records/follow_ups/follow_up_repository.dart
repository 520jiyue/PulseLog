import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';

enum FollowUpStatus {
  pending('pending', '待复查'),
  done('done', '已完成'),
  cancelled('cancelled', '已取消');

  const FollowUpStatus(this.code, this.label);

  final String code;
  final String label;

  static FollowUpStatus fromCode(String code) =>
      FollowUpStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => FollowUpStatus.pending,
      );
}

/// 复查计划与提醒仓储。
class FollowUpRepository {
  FollowUpRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<String> createFollowUp({
    required String profileId,
    required DateTime dueDate,
    required String content,
    String? visitId,
  }) async {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(content, 'content', '复查内容不能为空');
    }

    return _db.transaction(() async {
      final id = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final dueMs = dueDate.toUtc().millisecondsSinceEpoch;

      await _db.into(_db.followUps).insert(
            FollowUpsCompanion.insert(
              id: id,
              profileId: profileId,
              visitId: Value(visitId),
              dueDate: dueMs,
              content: trimmed,
              reminderStatus: Value(FollowUpStatus.pending.code),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );
      await _db.enqueueOutbox(
        entityTable: 'follow_ups',
        entityId: id,
        operation: SyncOperation.upsert,
        payload: {
          'id': id,
          'profile_id': profileId,
          'visit_id': visitId,
          'due_date': dueMs,
          'content': trimmed,
          'reminder_status': FollowUpStatus.pending.code,
          'created_at': now,
          'updated_at': now,
          'sync_version': 0,
          'device_id': deviceId,
        },
      );
      return id;
    });
  }

  Future<void> updateStatus(String id, FollowUpStatus status) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.followUps)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.followUps)..where((t) => t.id.equals(id))).write(
        FollowUpsCompanion(
          reminderStatus: Value(status.code),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'follow_ups',
        entityId: id,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': id,
          'reminder_status': status.code,
          'updated_at': now,
          'device_id': deviceId,
        },
      );
    });
  }

  Future<void> softDelete(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.followUps)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.followUps)..where((t) => t.id.equals(id))).write(
        FollowUpsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'follow_ups',
        entityId: id,
        operation: SyncOperation.delete,
        baseVersion: existing.syncVersion,
        payload: {
          'id': id,
          'deleted_at': now,
          'updated_at': now,
          'device_id': deviceId,
        },
      );
    });
  }

  Stream<List<FollowUp>> watchAll(String profileId) {
    return (_db.select(_db.followUps)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.dueDate)]))
        .watch();
  }
}
