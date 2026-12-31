import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';

enum MedicationStatus {
  active('active', '当前用药'),
  completed('completed', '已完成'),
  stopped('stopped', '已停用');

  const MedicationStatus(this.code, this.label);

  final String code;
  final String label;

  static MedicationStatus fromCode(String code) =>
      MedicationStatus.values.firstWhere(
        (e) => e.code == code,
        orElse: () => MedicationStatus.active,
      );
}

/// 用药记录仓储（区分当前用药与历史处方）。
class MedicationRepository {
  MedicationRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<String> createMedication({
    required String profileId,
    required String name,
    String dosage = '',
    String frequency = '',
    required DateTime startDate,
    DateTime? endDate,
    MedicationStatus status = MedicationStatus.active,
    String? visitId,
    String note = '',
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(name, 'name', '药品名称不能为空');
    }

    return _db.transaction(() async {
      final id = _uuid.v4();
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final startMs = startDate.toUtc().millisecondsSinceEpoch;
      final endMs = endDate?.toUtc().millisecondsSinceEpoch;

      await _db.into(_db.medications).insert(
            MedicationsCompanion.insert(
              id: id,
              profileId: profileId,
              visitId: Value(visitId),
              name: trimmed,
              dosage: Value(dosage.trim()),
              frequency: Value(frequency.trim()),
              startDate: startMs,
              endDate: Value(endMs),
              status: Value(status.code),
              note: Value(note.trim()),
              createdAt: now,
              updatedAt: now,
              deviceId: deviceId,
            ),
          );
      await _db.enqueueOutbox(
        entityTable: 'medications',
        entityId: id,
        operation: SyncOperation.upsert,
        payload: {
          'id': id,
          'profile_id': profileId,
          'visit_id': visitId,
          'name': trimmed,
          'dosage': dosage.trim(),
          'frequency': frequency.trim(),
          'start_date': startMs,
          'end_date': endMs,
          'status': status.code,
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

  Future<void> updateStatus(
    String id,
    MedicationStatus status, {
    DateTime? endDate,
  }) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.medications)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();
      final endMs = endDate?.toUtc().millisecondsSinceEpoch ??
          (status == MedicationStatus.active ? null : now);

      await (_db.update(_db.medications)..where((t) => t.id.equals(id))).write(
        MedicationsCompanion(
          status: Value(status.code),
          endDate: Value(endMs),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'medications',
        entityId: id,
        operation: SyncOperation.upsert,
        baseVersion: existing.syncVersion,
        payload: {
          'id': id,
          'status': status.code,
          'end_date': endMs,
          'updated_at': now,
          'device_id': deviceId,
        },
      );
    });
  }

  Future<void> softDelete(String id) async {
    await _db.transaction(() async {
      final existing = await (_db.select(_db.medications)
            ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (existing == null) return;
      final now = _db.nowMs();
      final deviceId = await _db.getOrCreateDeviceId();

      await (_db.update(_db.medications)..where((t) => t.id.equals(id))).write(
        MedicationsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          deviceId: Value(deviceId),
        ),
      );
      await _db.enqueueOutbox(
        entityTable: 'medications',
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

  Stream<List<Medication>> watchAll(String profileId) {
    return (_db.select(_db.medications)
          ..where((t) => t.profileId.equals(profileId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.startDate)]))
        .watch();
  }
}
